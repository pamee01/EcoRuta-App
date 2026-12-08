class UserModel {
  final String id;
  final String cedula;
  String name;
  String email;
  final String role; // 'citizen' | 'driver' | 'admin'
  String? zoneId;
  int ecoPoints;

  UserModel({
    required this.id,
    required this.cedula,
    required this.name,
    required this.email,
    required this.role,
    this.zoneId,
    this.ecoPoints = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'cedula': cedula,
        'name': name,
        'email': email,
        'role': role,
        'zoneId': zoneId,
        'ecoPoints': ecoPoints,
      };

  factory UserModel.fromJson(Map<String, dynamic> j) => UserModel(
        id: j['id'],
        cedula: j['cedula'],
        name: j['name'],
        email: j['email'],
        role: j['role'],
        zoneId: j['zoneId'],
        ecoPoints: j['ecoPoints'] ?? 0,
      );
}

class ReportModel {
  final String id;
  final String userId;
  final String? zoneId;
  final String description;
  final double lat;
  final double lng;
  final String? photoUrl;
  String status; // 'pending' | 'collected'
  final DateTime createdAt;

  ReportModel({
    required this.id,
    required this.userId,
    required this.description,
    required this.lat,
    required this.lng,
    required this.createdAt,
    this.zoneId,
    this.photoUrl,
    this.status = 'pending',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'userId': userId,
        'zoneId': zoneId,
        'description': description,
        'lat': lat,
        'lng': lng,
        'photoUrl': photoUrl,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ReportModel.fromJson(Map<String, dynamic> j) => ReportModel(
        id: j['id'],
        userId: j['userId'],
        zoneId: j['zoneId'],
        description: j['description'],
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        photoUrl: j['photoUrl'],
        status: j['status'],
        createdAt: DateTime.parse(j['createdAt']),
      );
}

class ZoneModel {
  final String id;
  final String name;
  final String schedule;
  final List<List<double>> path; // [[lat,lng], ...]

  ZoneModel({
    required this.id,
    required this.name,
    required this.schedule,
    required this.path,
  });

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'schedule': schedule, 'path': path};

  factory ZoneModel.fromJson(Map<String, dynamic> j) => ZoneModel(
        id: j['id'],
        name: j['name'],
        schedule: j['schedule'],
        path: (j['path'] as List)
            .map<List<double>>(
                (p) => (p as List).map<double>((e) => (e as num).toDouble()).toList())
            .toList(),
      );
}

class ChatMessage {
  final String zoneId;
  final String senderId;
  final String senderName;
  final String text;
  final DateTime at;

  ChatMessage({
    required this.zoneId,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.at,
  });

  Map<String, dynamic> toJson() => {
        'zoneId': zoneId,
        'senderId': senderId,
        'senderName': senderName,
        'text': text,
        'at': at.toIso8601String(),
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        zoneId: j['zoneId'],
        senderId: j['senderId'],
        senderName: j['senderName'],
        text: j['text'],
        at: DateTime.parse(j['at']),
      );
}

class Reward {
  final String id;
  final String name;
  final int cost;
  Reward(this.id, this.name, this.cost);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'cost': cost};
  factory Reward.fromJson(Map<String, dynamic> j) =>
      Reward(j['id'], j['name'], j['cost']);
}
