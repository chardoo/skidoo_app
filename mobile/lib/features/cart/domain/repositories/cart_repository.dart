abstract class CartRepository {
  Future<Map<String, dynamic>> initiatePayment(String email, String amount);
  Future<Map<String, dynamic>> completePayment(Map<String, dynamic> payload);
  Future<void> downloadImage(String url);

  /// POST /client/payments/free — save images to gallery without payment.
  /// [items] is a list of maps with keys: pictureId, clientId, userId.
  Future<void> saveImagesFree(List<Map<String, String>> items);

  /// POST /client/payments/initialize-images — start Paystack checkout for specific images.
  ///
  /// [platform] is what the app says it is running on — `'ios'` or nothing.
  /// The server refuses this rail for an iPhone while photos are sold through
  /// the App Store. Nothing should call this directly to buy a photo; go
  /// through `core/purchase/photo_checkout.dart`, which picks the rail.
  Future<Map<String, dynamic>> initializeImages({
    required String email,
    required String clientId,
    required List<String> pictureIds,
    String? platform,
  });

  /// POST /client/payments/complete-images — confirm payment after Paystack redirect.
  /// [pictures] is a list of maps with keys: pictureId, userId (photographer).
  Future<Map<String, dynamic>> completeImages({
    required String referenceId,
    required String clientId,
    required List<Map<String, String>> pictures,
  });

  // ── Buying on an iPhone ───────────────────────────────────────────────────
  //
  // Apple sells pre-registered products, not arbitrary amounts, so a basket is
  // agreed with the server first and recognised afterwards by a token that
  // travels with the purchase. Driven by
  // `core/purchase/photo_checkout.dart` — these are not for calling directly.

  /// GET /client/payments/ios/quote — what this basket would cost on iOS.
  ///
  /// Side-effect free, so a checkout screen can label its button honestly
  /// without leaving a pending order behind every time somebody opens a cart.
  /// The iOS total is not the sum of the photo prices.
  Future<Map<String, dynamic>> iosQuote({
    required List<String> pictureIds,
  });

  /// POST /client/payments/ios/intent — agree the basket, get a product and token.
  ///
  /// Nothing is bought or granted here. It records what was agreed so the
  /// transaction that comes back later can be matched to it.
  ///
  /// [unsellableProducts] are rungs this device has already been quoted and
  /// StoreKit refused — the server quotes above them instead of repeating one
  /// that cannot be bought.
  Future<Map<String, dynamic>> iosIntent({
    required String clientId,
    required List<String> pictureIds,
    List<String> unsellableProducts,
  });

  /// POST /client/payments/ios/verify — hand Apple's receipt over for the photos.
  ///
  /// The app never decides whether a purchase succeeded; only Apple's
  /// signature counts and only the server checks it.
  Future<Map<String, dynamic>> iosVerify({
    required String clientId,
    required String orderToken,
    required String signedTransaction,
  });
}
