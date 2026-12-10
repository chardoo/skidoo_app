class PhotographerModel {
  String id = "";
  String name = "";
  String email = "";
  String contact = "";
  String? imageUrl;
  double? rating;

  /// Whether the platform vouches for this creator, and for what.
  ///
  /// Carried here because a photographer is named on cards and tiles that
  /// never had the badge at all — the mark belongs wherever the creator is,
  /// not only on their profile. `verificationCategory` is the slug an admin
  /// assigned; null is the plain tick. See `VerificationBadges`.
  bool verified = false;
  String? verificationCategory;

  PhotographerModel(
    this.id,
    this.email,
    this.name,
    this.contact, {
    this.imageUrl,
    this.rating,
    this.verified = false,
    this.verificationCategory,
  });

  PhotographerModel.empty() {
    id = "";
    email = "";
    name = "";
    contact = "";
  }

  //deserialization
  factory PhotographerModel.fromJson(Map<String, dynamic> json) {
    return PhotographerModel(
      json["id"] as String,
      json["email"] as String,
      json["name"] as String,
      json["contact"] as String,
      imageUrl: json["imageUrl"] as String?,
      rating: (json["rating"] as num?)?.toDouble(),
      verified: json["verified_by_admin"] == true || json["verified"] == true,
      verificationCategory: json["verification"]?.toString(),
    );
  }

  //serialization
  Map<String, dynamic> toJson() {
    var map = {
      "id": id,
      "email": email,
      "name": name,
      "contact": contact,
      if (imageUrl != null) "imageUrl": imageUrl,
      if (rating != null) "rating": rating,
    };
    return map;
  }

  @override
  String toString() {
    return "LoginResponseObject = [ id: $id, email: $email, contact: $contact, "
        "name: $name,]";
  }
}
