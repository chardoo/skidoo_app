import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:jperg_app/core/di/service_locator.dart';
import 'package:jperg_app/core/error/exceptions.dart';
import 'package:jperg_app/core/purchase/ios_store.dart';
import 'package:jperg_app/core/purchase/photo_payment_rail.dart';
import 'package:jperg_app/core/utils/gallery_refresh_signal.dart';
import 'package:jperg_app/features/gallery/data/purchased_photos.dart';
import 'package:jperg_app/features/cart/domain/repositories/cart_repository.dart';
import 'package:jperg_app/features/cart/domain/usecases/download_image_usecase.dart';
import 'package:jperg_app/models/photos/Photo.dart';
import 'package:jperg_app/services/auth_service.dart';

part 'cart_event.dart';
part 'cart_state.dart';

class CartBloc extends Bloc<CartEvent, CartState> {
  /// Both halves of a purchase go through the repository's *-images calls:
  /// the basket is a list of picture ids and the server prices it. See
  /// [_onPaymentInitiated].
  final CartRepository _repository;

  /// Which rail this basket is paid on, and the whole of that decision. The
  /// bloc does not know whether it is talking to Apple or to Paystack — see
  /// core/purchase/photo_payment_rail.dart.
  final PhotoPaymentRail _rail;

  final DownloadImageUseCase _downloadImageUseCase;
  final AuthService _authService;

  CartBloc({
    required CartRepository repository,
    required DownloadImageUseCase downloadImageUseCase,
    required PhotoPaymentRail rail,
  })  : _repository = repository,
        _rail = rail,
        _downloadImageUseCase = downloadImageUseCase,
        _authService = sl<AuthService>(),
        super(const CartState()) {
    on<CartItemAdded>(_onItemAdded);
    on<CartItemRemoved>(_onItemRemoved);
    on<CartItemsReplaced>(_onItemsReplaced);
    on<CartPaymentInitiated>(_onPaymentInitiated);
    on<CartPaymentCompleted>(_onPaymentCompleted);
    on<CartImageDownloaded>(_onImageDownloaded);
    on<CartCleared>(_onCartCleared);
    on<CartMessageDismissed>(_onMessageDismissed);
  }

  double _calculateTotal(List<Photo> items) =>
      items.fold(0.0, (sum, item) => sum + item.price);

  void _onItemAdded(CartItemAdded event, Emitter<CartState> emit) {
    if (state.items.any((i) => i.id == event.photo.id)) {
      emit(state.copyWith(successMessage: 'Already in cart.'));
      return;
    }
    final updated = List<Photo>.from(state.items)..add(event.photo);
    emit(state.copyWith(
      items: updated,
      totalAmount: _calculateTotal(updated),
      successMessage: 'Image added to cart.',
    ));

  }

  void _onItemRemoved(CartItemRemoved event, Emitter<CartState> emit) {
    final updated = state.items.where((i) => i.id != event.photo.id).toList();
    emit(state.copyWith(
      items: updated,
      totalAmount: _calculateTotal(updated),
      successMessage: 'Image removed.',
    ));

  }

  void _onItemsReplaced(CartItemsReplaced event, Emitter<CartState> emit) {
    final updated = List<Photo>.from(event.photos);
    emit(state.copyWith(
      items: updated,
      totalAmount: _calculateTotal(updated),
      // No success message: this is a screen setting up its own basket before
      // checking out, not a person adding something. "Image added to cart."
      // for each of nine photos would be nine snackbars nobody asked for.
      clearMessages: true,
    ));

  }

  Future<void> _onPaymentInitiated(
      CartPaymentInitiated event, Emitter<CartState> emit) async {
    if (state.items.isEmpty) {
      emit(state.copyWith(errorMessage: 'Cart is empty.'));
      return;
    }
    emit(
        state.copyWith(status: CartStatus.paymentLoading, clearMessages: true));
    try {
      final email = await _authService.getEmail();
      final clientId = await _authService.getUserId();

      // The server prices the basket from the picture ids. This used to send
      // `totalAmount.toString()` to /payments/initialize, which is a Dart
      // double — "60.0" — and the endpoint parsed it with int(), so every
      // checkout answered 500 before Paystack was reached. Sending the ids
      // instead removes the amount from the client altogether: the price of a
      // photo is the server's to know, and the total is now checked against
      // it again at completion.
      //
      // Which rail it is paid on is [PhotoPaymentRail]'s decision. On an iPhone
      // with App Store purchasing on, the whole purchase finishes inside this
      // call and there is no URL to open — so there are two shapes of success
      // here rather than one.
      final outcome = await _rail.start(
        clientId: clientId,
        email: email,
        pictureIds: state.items.map((i) => i.id).toList(),
      );

      switch (outcome) {
        case RailPaystack(
            authorizationUrl: final authUrl,
            reference: final referenceId,
          ):
          emit(state.copyWith(
            status: CartStatus.paymentInitiated,
            paymentUrl: authUrl,
            referenceId: referenceId,
          ));

        case RailGranted(count: final count):
          // Apple took the payment and the server has already granted the
          // photos, so this skips the whole /complete-images step the card
          // rail needs. Everything that step does for the rest of the app
          // still has to happen here.
          GalleryRefreshSignal.bump();
          purchasedPhotosOrNull()?.add([for (final item in state.items) item.id]);
          emit(state.copyWith(
            status: CartStatus.paymentSuccess,
            items: [],
            totalAmount: 0,
            referenceId: '',
            successMessage: count == 1
                ? 'Payment successful! Check your Gallery.'
                : 'Payment successful! $count photos are in your Gallery.',
          ));

        case RailCancelled():
          // Backing out of Apple's sheet is the same event as closing the
          // Paystack page without paying, and [paymentAbandoned] already means
          // exactly that: keep the basket, say nothing.
          emit(state.copyWith(
              status: CartStatus.paymentAbandoned, clearMessages: true));
      }
    } on NetworkException catch (e) {
      emit(state.copyWith(
          status: CartStatus.paymentFailure, errorMessage: e.message));
    } on ServerException catch (e) {
      emit(state.copyWith(
          status: CartStatus.paymentFailure, errorMessage: e.message));
    } on StoreUnavailable catch (e) {
      // The App Store itself cannot sell this — purchasing restricted by
      // Screen Time, or a price point missing from App Store Connect. Its own
      // message says which, and "Payment failed" would say neither.
      emit(state.copyWith(
          status: CartStatus.paymentFailure, errorMessage: e.message));
    } on PurchaseStillSettling {
      emit(state.copyWith(
          status: CartStatus.paymentFailure,
          errorMessage: 'An earlier purchase is still being confirmed. '
              'Please try again in a moment.'));
    } catch (e) {
      emit(state.copyWith(
          status: CartStatus.paymentFailure,
          errorMessage: 'Payment failed. Please try again.'));
    }
  }

  Future<void> _onPaymentCompleted(
      CartPaymentCompleted event, Emitter<CartState> emit) async {
    emit(state.copyWith(status: CartStatus.paymentLoading));
    try {
      final clientId = await _authService.getUserId();
      final response = await _repository.completeImages(
        referenceId: state.referenceId,
        clientId: clientId,
        pictures: state.items
            .map((item) => {'pictureId': item.id, 'userId': item.userId})
            .toList(),
      );
      if (response['paidImages'] != null &&
          response['paidImages']['count'] != null &&
          (response['paidImages']['count'] as int) > 0) {
        // Newly purchased photos are now in the gallery — refresh it.
        GalleryRefreshSignal.bump();
        // And the viewer still on screen behind this: the download button is
        // drawn off the purchased id set, which would otherwise not know about
        // these until the next session. Fed the ids rather than told to
        // refetch — the cart is holding exactly what it just bought.
        purchasedPhotosOrNull()?.add([for (final item in state.items) item.id]);
        emit(state.copyWith(
          status: CartStatus.paymentSuccess,
          items: [],
          totalAmount: 0,
          referenceId: '',
          successMessage: 'Payment successful! Check your Gallery.',
        ));
      } else {
        emit(_settlementRefused(
            event, 'Payment unsuccessful. Please try again.'));
      }
    } on NetworkException catch (e) {
      emit(_settlementRefused(event, e.message));
    } on ServerException catch (e) {
      emit(_settlementRefused(event, e.message));
    } catch (e) {
      emit(_settlementRefused(event, 'Payment verification failed.'));
    }
  }

  /// The settlement did not produce any photos.
  ///
  /// Which of two things that is depends on how the checkout ended, and the
  /// event carries the answer — see [CartPaymentCompleted.quiet]. A buyer who
  /// was redirected back with a reference and then refused has a problem worth
  /// reporting; a buyer who closed the page is almost always one who changed
  /// their mind, and the basket is left intact so pressing Buy again does not
  /// start from nothing.
  CartState _settlementRefused(CartPaymentCompleted event, String message) =>
      event.quiet
          ? state.copyWith(status: CartStatus.paymentAbandoned)
          : state.copyWith(
              status: CartStatus.paymentFailure,
              items: [],
              totalAmount: 0,
              referenceId: '',
              errorMessage: message,
            );

  Future<void> _onImageDownloaded(
      CartImageDownloaded event, Emitter<CartState> emit) async {
    emit(state.copyWith(status: CartStatus.downloading, clearMessages: true));
    try {
      await _downloadImageUseCase(DownloadImageParams(event.url));
      emit(state.copyWith(
        status: CartStatus.downloadSuccess,
        successMessage: 'Image downloaded successfully.',
      ));
    } on NetworkException catch (e) {
      emit(state.copyWith(
          status: CartStatus.downloadFailure, errorMessage: e.message));
    } on ServerException catch (e) {
      emit(state.copyWith(
          status: CartStatus.downloadFailure, errorMessage: e.message));
    } catch (e) {
      emit(state.copyWith(
          status: CartStatus.downloadFailure,
          errorMessage: 'Download failed.'));
    }
  }

  void _onCartCleared(CartCleared event, Emitter<CartState> emit) {
    emit(const CartState());
  }

  void _onMessageDismissed(
      CartMessageDismissed event, Emitter<CartState> emit) {
    emit(state.copyWith(status: CartStatus.idle, clearMessages: true));
  }
}
