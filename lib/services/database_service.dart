import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/app_models.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._();
  DatabaseService._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'smart_measure_pro.db');
    _db = await openDatabase(
      fullPath,
      version: 1,
      onCreate: _onCreate,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE projects (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        customer_name TEXT,
        customer_phone TEXT,
        address TEXT,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE measurements (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL,
        room_name TEXT NOT NULL,
        mode TEXT NOT NULL,
        points_json TEXT NOT NULL,
        segments_json TEXT NOT NULL,
        gross_area_sqm REAL NOT NULL,
        deduction_area_sqm REAL DEFAULT 0,
        height_meters REAL,
        photo_path TEXT,
        notes_json TEXT,
        is_manual_override INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE material_templates (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        unit_name TEXT NOT NULL,
        coverage_per_unit_sqm REAL NOT NULL,
        default_waste_percent REAL NOT NULL,
        material_price_per_unit REAL NOT NULL,
        labor_price_per_sqm REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE boq_items (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL,
        title TEXT NOT NULL,
        area_sqm REAL NOT NULL,
        waste_percent REAL NOT NULL,
        unit_name TEXT NOT NULL,
        coverage_per_unit_sqm REAL NOT NULL,
        required_units INTEGER NOT NULL,
        material_price_per_unit REAL NOT NULL,
        labor_price_per_sqm REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE shop_profile (
        id INTEGER PRIMARY KEY,
        shop_name TEXT,
        owner_name TEXT,
        phone TEXT,
        address TEXT,
        tax_id TEXT,
        bank_info TEXT
      )
    ''');

    await _seedDefaultTemplates(db);
    await db.insert('shop_profile', const ShopProfile().toMap());
  }

  Future<void> _seedDefaultTemplates(Database db) async {
    final defaults = [
      const MaterialTemplate(
        id: 'tpl_tile_60x60',
        name: 'ปูกระเบื้องแกรนิตโต้ 60x60 ซม.',
        category: 'งานพื้น',
        unitName: 'กล่อง',
        coveragePerUnitSqm: 1.44,
        defaultWastePercent: 10.0,
        materialPricePerUnit: 390.0,
        laborPricePerSqm: 350.0,
      ),
      const MaterialTemplate(
        id: 'tpl_spc_floor',
        name: 'ปูพื้นกระเบื้องยาง SPC คลิกล็อก',
        category: 'งานพื้น',
        unitName: 'กล่อง',
        coveragePerUnitSqm: 2.20,
        defaultWastePercent: 8.0,
        materialPricePerUnit: 790.0,
        laborPricePerSqm: 180.0,
      ),
      const MaterialTemplate(
        id: 'tpl_paint_interior',
        name: 'ทาสีน้ำอะคริลิกภายใน (2 เที่ยว)',
        category: 'งานสี',
        unitName: 'ถัง (9 ลิตร)',
        coveragePerUnitSqm: 35.0,
        defaultWastePercent: 10.0,
        materialPricePerUnit: 1650.0,
        laborPricePerSqm: 95.0,
      ),
      const MaterialTemplate(
        id: 'tpl_gypsum_ceiling',
        name: 'ฝ้าเพดานยิปซัมฉาบเรียบ 9 มม.',
        category: 'งานฝ้า',
        unitName: 'แผ่น',
        coveragePerUnitSqm: 2.88,
        defaultWastePercent: 10.0,
        materialPricePerUnit: 195.0,
        laborPricePerSqm: 260.0,
      ),
      const MaterialTemplate(
        id: 'tpl_wallpaper',
        name: 'ติดวอลเปเปอร์ไวนิล',
        category: 'งานผนัง',
        unitName: 'ม้วน',
        coveragePerUnitSqm: 4.80,
        defaultWastePercent: 12.0,
        materialPricePerUnit: 650.0,
        laborPricePerSqm: 120.0,
      ),
    ];

    for (final item in defaults) {
      await db.insert('material_templates', item.toMap());
    }
  }

  // --- Projects ---
  Future<List<Project>> getProjects() async {
    final db = await database;
    final rows = await db.query('projects', orderBy: 'updated_at DESC');
    return rows.map(Project.fromMap).toList();
  }

  Future<void> upsertProject(Project project) async {
    final db = await database;
    await db.insert(
      'projects',
      project.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteProject(String id) async {
    final db = await database;
    await db.delete('projects', where: 'id = ?', whereArgs: [id]);
    await db.delete('measurements', where: 'project_id = ?', whereArgs: [id]);
    await db.delete('boq_items', where: 'project_id = ?', whereArgs: [id]);
  }

  // --- Measurements ---
  Future<List<MeasurementRecord>> getMeasurements(String projectId) async {
    final db = await database;
    final rows = await db.query(
      'measurements',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
    );
    return rows.map(MeasurementRecord.fromMap).toList();
  }

  Future<void> upsertMeasurement(MeasurementRecord record) async {
    final db = await database;
    await db.insert(
      'measurements',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- Material Templates ---
  Future<List<MaterialTemplate>> getMaterialTemplates() async {
    final db = await database;
    final rows = await db.query('material_templates', orderBy: 'category, name');
    return rows.map(MaterialTemplate.fromMap).toList();
  }

  Future<void> upsertMaterialTemplate(MaterialTemplate tpl) async {
    final db = await database;
    await db.insert(
      'material_templates',
      tpl.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // --- BOQ Items ---
  Future<List<BoqLineItem>> getBoqItems(String projectId) async {
    final db = await database;
    final rows = await db.query(
      'boq_items',
      where: 'project_id = ?',
      whereArgs: [projectId],
    );
    return rows.map(BoqLineItem.fromMap).toList();
  }

  Future<void> upsertBoqItem(BoqLineItem item) async {
    final db = await database;
    await db.insert(
      'boq_items',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteBoqItem(String id) async {
    final db = await database;
    await db.delete('boq_items', where: 'id = ?', whereArgs: [id]);
  }

  // --- Shop Profile ---
  Future<ShopProfile> getShopProfile() async {
    final db = await database;
    final rows = await db.query('shop_profile', where: 'id = 1');
    if (rows.isEmpty) return const ShopProfile();
    return ShopProfile.fromMap(rows.first);
  }

  Future<void> saveShopProfile(ShopProfile profile) async {
    final db = await database;
    await db.insert(
      'shop_profile',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
