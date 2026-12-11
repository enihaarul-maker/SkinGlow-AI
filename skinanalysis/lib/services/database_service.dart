import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/user_model.dart';
import '../models/profile_model.dart';
import '../models/analysis_model.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._internal();
  static Database? _database;

  DatabaseService._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'skinglow.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        salt TEXT NOT NULL,
        created_at TEXT NOT NULL,
        profile_completed INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE profiles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL UNIQUE,
        age INTEGER NOT NULL,
        gender TEXT NOT NULL,
        height REAL NOT NULL,
        weight REAL NOT NULL,
        skin_type TEXT NOT NULL,
        allergies TEXT,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE analyses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        image_path TEXT NOT NULL,
        analysis_date TEXT NOT NULL,
        overall_score REAL NOT NULL,
        acne_score REAL NOT NULL,
        redness_score REAL NOT NULL,
        dryness_score REAL NOT NULL,
        dark_spots_score REAL NOT NULL,
        recommendations TEXT NOT NULL,
        comparison_notes TEXT,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');
  }

  // ── User CRUD ──────────────────────────────────────────────
  Future<int> insertUser(UserModel user) async {
    final db = await database;
    return await db.insert('users', user.toMap());
  }

  Future<UserModel?> getUserByEmail(String email) async {
    final db = await database;
    final maps = await db.query(
      'users',
      where: 'email = ?',
      whereArgs: [email],
    );
    if (maps.isEmpty) return null;
    return UserModel.fromMap(maps.first);
  }

  Future<UserModel?> getUserById(int id) async {
    final db = await database;
    final maps = await db.query(
      'users',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (maps.isEmpty) return null;
    return UserModel.fromMap(maps.first);
  }

  Future<int> updateUser(UserModel user) async {
    final db = await database;
    return await db.update(
      'users',
      user.toMap(),
      where: 'id = ?',
      whereArgs: [user.id],
    );
  }

  // ── Profile CRUD ───────────────────────────────────────────
  Future<int> insertProfile(ProfileModel profile) async {
    final db = await database;
    return await db.insert('profiles', profile.toMap());
  }

  Future<ProfileModel?> getProfile(int userId) async {
    final db = await database;
    final maps = await db.query(
      'profiles',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    if (maps.isEmpty) return null;
    return ProfileModel.fromMap(maps.first);
  }

  Future<int> updateProfile(ProfileModel profile) async {
    final db = await database;
    return await db.update(
      'profiles',
      profile.toMap(),
      where: 'id = ?',
      whereArgs: [profile.id],
    );
  }

  // ── Analysis CRUD ─────────────────────────────────────────
  Future<int> insertAnalysis(AnalysisModel analysis) async {
    final db = await database;
    return await db.insert('analyses', analysis.toMap());
  }

  Future<List<AnalysisModel>> getAnalyses(int userId) async {
    final db = await database;
    final maps = await db.query(
      'analyses',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'analysis_date DESC',
    );
    return maps.map((map) => AnalysisModel.fromMap(map)).toList();
  }

  Future<List<AnalysisModel>> getLastNAnalyses(int userId, int n) async {
    final db = await database;
    final maps = await db.query(
      'analyses',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'analysis_date DESC',
      limit: n,
    );
    return maps.map((map) => AnalysisModel.fromMap(map)).toList();
  }

  Future<AnalysisModel?> getLatestAnalysis(int userId) async {
    final analyses = await getLastNAnalyses(userId, 1);
    return analyses.isNotEmpty ? analyses.first : null;
  }

  Future<int> getAnalysisCount(int userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM analyses WHERE user_id = ?',
      [userId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> deleteAnalysis(int id) async {
    final db = await database;
    return await db.delete(
      'analyses',
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}
