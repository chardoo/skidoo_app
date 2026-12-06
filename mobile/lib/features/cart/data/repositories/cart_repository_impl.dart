import 'package:jperg_app/core/error/exceptions.dart';
import 'package:jperg_app/features/cart/data/datasources/cart_remote_data_source.dart';
import 'package:jperg_app/features/cart/domain/repositories/cart_repository.dart';

class CartRepositoryImpl implements CartRepository {
  final CartRemoteDataSource _remoteDataSource;
  CartRepositoryImpl(this._remoteDataSource);

  @override
  Future<Map<String, dynamic>> initiatePayment(
      String email, String amount) async {
    try {
      return await _remoteDataSource.initiatePayment(email, amount);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Payment initiation error: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> completePayment(
      Map<String, dynamic> payload) async {
    try {
      return await _remoteDataSource.completePayment(payload);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Payment completion error: $e');
    }
  }

  @override
  Future<void> downloadImage(String url) async {
    try {
      await _remoteDataSource.downloadImage(url);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Download error: $e');
    }
  }

  @override
  Future<void> saveImagesFree(List<Map<String, String>> items) async {
    try {
      await _remoteDataSource.saveImagesFree(items);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Free save error: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> initializeImages({
    required String email,
    required String clientId,
    required List<String> pictureIds,
    String? platform,
  }) async {
    try {
      return await _remoteDataSource.initializeImages(
          email: email,
          clientId: clientId,
          pictureIds: pictureIds,
          platform: platform);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Initialize-images error: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> completeImages({
    required String referenceId,
    required String clientId,
    required List<Map<String, String>> pictures,
  }) async {
    try {
      return await _remoteDataSource.completeImages(
          referenceId: referenceId, clientId: clientId, pictures: pictures);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('Complete-images error: $e');
    }
  }

  // ── Buying on an iPhone ───────────────────────────────────────────────────
  //
  // Straight passthroughs. The rail these belong to, and when to use it, is
  // `core/purchase/photo_checkout.dart`'s decision, not this layer's.

  @override
  Future<Map<String, dynamic>> iosQuote({
    required List<String> pictureIds,
  }) async {
    try {
      return await _remoteDataSource.iosQuote(pictureIds: pictureIds);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('iOS quote error: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> iosIntent({
    required String clientId,
    required List<String> pictureIds,
    List<String> unsellableProducts = const [],
  }) async {
    try {
      return await _remoteDataSource.iosIntent(
          clientId: clientId,
          pictureIds: pictureIds,
          unsellableProducts: unsellableProducts);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('iOS intent error: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> iosVerify({
    required String clientId,
    required String orderToken,
    required String signedTransaction,
  }) async {
    try {
      return await _remoteDataSource.iosVerify(
          clientId: clientId,
          orderToken: orderToken,
          signedTransaction: signedTransaction);
    } on NetworkException {
      rethrow;
    } on ServerException {
      rethrow;
    } catch (e) {
      throw ServerException('iOS verify error: $e');
    }
  }
}
