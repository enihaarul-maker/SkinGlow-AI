class ProfileModel {
  final int? id;
  final int userId;
  final int age;
  final String gender;
  final double height;
  final double weight;
  final String skinType;
  final String? allergies;

  ProfileModel({
    this.id,
    required this.userId,
    required this.age,
    required this.gender,
    required this.height,
    required this.weight,
    required this.skinType,
    this.allergies,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'user_id': userId,
      'age': age,
      'gender': gender,
      'height': height,
      'weight': weight,
      'skin_type': skinType,
      'allergies': allergies,
    };
  }

  factory ProfileModel.fromMap(Map<String, dynamic> map) {
    return ProfileModel(
      id: map['id'] as int?,
      userId: map['user_id'] as int,
      age: map['age'] as int,
      gender: map['gender'] as String,
      height: (map['height'] as num).toDouble(),
      weight: (map['weight'] as num).toDouble(),
      skinType: map['skin_type'] as String,
      allergies: map['allergies'] as String?,
    );
  }
}
