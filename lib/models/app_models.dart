import 'dart:convert';
import 'dart:math' as math;

enum ProjectStatus { survey, quoted, inProgress, approved, completed }

extension ProjectStatusX on ProjectStatus {
  String get labelTh {
    switch (this) {
      case ProjectStatus.survey:
        return 'สำรวจหน้างาน';
      case ProjectStatus.quoted:
        return 'เสนอราคาแล้ว';
      case ProjectStatus.inProgress:
        return 'กำลังดำเนินการ';
      case ProjectStatus.approved:
        return 'อนุมัติแล้ว';
      case ProjectStatus.completed:
        return 'เสร็จสิ้น';
    }
  }
}

enum MeasureMode { line, area, photoMarkup }

class MeasurePoint3D {
  final double x;
  final double y;
  final double z;

  const MeasurePoint3D(this.x, this.y, this.z);

  double distanceTo(MeasurePoint3D other) {
    final dx = other.x - x;
    final dy = other.y - y;
    final dz = other.z - z;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z};

  factory MeasurePoint3D.fromJson(Map<String, dynamic> json) => MeasurePoint3D(
        (json['x'] as num).toDouble(),
        (json['y'] as num).toDouble(),
        (json['z'] as num).toDouble(),
      );
}

class Project {
  final String id;
  final String name;
  final String customerName;
  final String customerPhone;
  final String address;
  final ProjectStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Project({
    required this.id,
    required this.name,
    required this.customerName,
    this.customerPhone = '',
    this.address = '',
    this.status = ProjectStatus.survey,
    required this.createdAt,
    required this.updatedAt,
  });

  Project copyWith({
    String? name,
    String? customerName,
    String? customerPhone,
    String? address,
    ProjectStatus? status,
    DateTime? updatedAt,
  }) {
    return Project(
      id: id,
      name: name ?? this.name,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      address: address ?? this.address,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'address': address,
        'status': status.name,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Project.fromMap(Map<String, dynamic> map) => Project(
        id: map['id'] as String,
        name: map['name'] as String,
        customerName: map['customer_name'] as String? ?? '',
        customerPhone: map['customer_phone'] as String? ?? '',
        address: map['address'] as String? ?? '',
        status: ProjectStatus.values.firstWhere(
          (e) => e.name == map['status'],
          orElse: () => ProjectStatus.survey,
        ),
        createdAt: DateTime.parse(map['created_at'] as String),
        updatedAt: DateTime.parse(map['updated_at'] as String),
      );
}

class MarkupNote {
  final String id;
  final double relX; // 0.0 - 1.0 relative canvas/photo position
  final double relY;
  final String label;
  final String category; // 'electric', 'plumbing', 'defect', 'general'

  const MarkupNote({
    required this.id,
    required this.relX,
    required this.relY,
    required this.label,
    this.category = 'general',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'relX': relX,
        'relY': relY,
        'label': label,
        'category': category,
      };

  factory MarkupNote.fromJson(Map<String, dynamic> json) => MarkupNote(
        id: json['id'] as String,
        relX: (json['relX'] as num).toDouble(),
        relY: (json['relY'] as num).toDouble(),
        label: json['label'] as String,
        category: json['category'] as String? ?? 'general',
      );
}

class MeasurementRecord {
  final String id;
  final String projectId;
  final String roomName;
  final MeasureMode mode;
  final List<MeasurePoint3D> points;
  final List<double> segmentLengthsMeters;
  final double grossAreaSqm;
  final double deductionAreaSqm; // doors / windows
  final double? heightMeters;
  final String? photoPath;
  final List<MarkupNote> notes;
  final bool isManualOverride;
  final DateTime createdAt;

  const MeasurementRecord({
    required this.id,
    required this.projectId,
    required this.roomName,
    required this.mode,
    required this.points,
    required this.segmentLengthsMeters,
    required this.grossAreaSqm,
    this.deductionAreaSqm = 0.0,
    this.heightMeters,
    this.photoPath,
    this.notes = const [],
    this.isManualOverride = false,
    required this.createdAt,
  });

  double get netAreaSqm => math.max(0.0, grossAreaSqm - deductionAreaSqm);

  double get totalLengthMeters =>
      segmentLengthsMeters.fold(0.0, (sum, len) => sum + len);

  MeasurementRecord copyWith({
    String? roomName,
    List<double>? segmentLengthsMeters,
    double? grossAreaSqm,
    double? deductionAreaSqm,
    double? heightMeters,
    String? photoPath,
    List<MarkupNote>? notes,
    bool? isManualOverride,
  }) {
    return MeasurementRecord(
      id: id,
      projectId: projectId,
      roomName: roomName ?? this.roomName,
      mode: mode,
      points: points,
      segmentLengthsMeters: segmentLengthsMeters ?? this.segmentLengthsMeters,
      grossAreaSqm: grossAreaSqm ?? this.grossAreaSqm,
      deductionAreaSqm: deductionAreaSqm ?? this.deductionAreaSqm,
      heightMeters: heightMeters ?? this.heightMeters,
      photoPath: photoPath ?? this.photoPath,
      notes: notes ?? this.notes,
      isManualOverride: isManualOverride ?? this.isManualOverride,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'project_id': projectId,
        'room_name': roomName,
        'mode': mode.name,
        'points_json': jsonEncode(points.map((p) => p.toJson()).toList()),
        'segments_json': jsonEncode(segmentLengthsMeters),
        'gross_area_sqm': grossAreaSqm,
        'deduction_area_sqm': deductionAreaSqm,
        'height_meters': heightMeters,
        'photo_path': photoPath,
        'notes_json': jsonEncode(notes.map((n) => n.toJson()).toList()),
        'is_manual_override': isManualOverride ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
      };

  factory MeasurementRecord.fromMap(Map<String, dynamic> map) {
    final ptsRaw = jsonDecode(map['points_json'] as String) as List<dynamic>;
    final segRaw = jsonDecode(map['segments_json'] as String) as List<dynamic>;
    final notesRaw = jsonDecode(map['notes_json'] as String? ?? '[]') as List<dynamic>;
    return MeasurementRecord(
      id: map['id'] as String,
      projectId: map['project_id'] as String,
      roomName: map['room_name'] as String,
      mode: MeasureMode.values.firstWhere(
        (e) => e.name == map['mode'],
        orElse: () => MeasureMode.area,
      ),
      points: ptsRaw
          .map((e) => MeasurePoint3D.fromJson(e as Map<String, dynamic>))
          .toList(),
      segmentLengthsMeters: segRaw.map((e) => (e as num).toDouble()).toList(),
      grossAreaSqm: (map['gross_area_sqm'] as num).toDouble(),
      deductionAreaSqm: (map['deduction_area_sqm'] as num? ?? 0).toDouble(),
      heightMeters: (map['height_meters'] as num?)?.toDouble(),
      photoPath: map['photo_path'] as String?,
      notes: notesRaw
          .map((e) => MarkupNote.fromJson(e as Map<String, dynamic>))
          .toList(),
      isManualOverride: (map['is_manual_override'] as int? ?? 0) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class MaterialTemplate {
  final String id;
  final String name;
  final String category; // กระเบื้อง, สี, ฝ้า, พื้น
  final String unitName; // กล่อง, ถัง, แผ่น, ตร.ม.
  final double coveragePerUnitSqm; // เช่น 1.44 ตร.ม./กล่อง
  final double defaultWastePercent; // เช่น 10%
  final double materialPricePerUnit;
  final double laborPricePerSqm;

  const MaterialTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.unitName,
    required this.coveragePerUnitSqm,
    required this.defaultWastePercent,
    required this.materialPricePerUnit,
    required this.laborPricePerSqm,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'unit_name': unitName,
        'coverage_per_unit_sqm': coveragePerUnitSqm,
        'default_waste_percent': defaultWastePercent,
        'material_price_per_unit': materialPricePerUnit,
        'labor_price_per_sqm': laborPricePerSqm,
      };

  factory MaterialTemplate.fromMap(Map<String, dynamic> map) => MaterialTemplate(
        id: map['id'] as String,
        name: map['name'] as String,
        category: map['category'] as String,
        unitName: map['unit_name'] as String,
        coveragePerUnitSqm: (map['coverage_per_unit_sqm'] as num).toDouble(),
        defaultWastePercent: (map['default_waste_percent'] as num).toDouble(),
        materialPricePerUnit: (map['material_price_per_unit'] as num).toDouble(),
        laborPricePerSqm: (map['labor_price_per_sqm'] as num).toDouble(),
      );
}

class BoqLineItem {
  final String id;
  final String projectId;
  final String title;
  final double areaSqm;
  final double wastePercent;
  final String unitName;
  final double coveragePerUnitSqm;
  final int requiredUnits;
  final double materialPricePerUnit;
  final double laborPricePerSqm;

  const BoqLineItem({
    required this.id,
    required this.projectId,
    required this.title,
    required this.areaSqm,
    required this.wastePercent,
    required this.unitName,
    required this.coveragePerUnitSqm,
    required this.requiredUnits,
    required this.materialPricePerUnit,
    required this.laborPricePerSqm,
  });

  double get materialTotal => requiredUnits * materialPricePerUnit;
  double get laborTotal => areaSqm * laborPricePerSqm;
  double get lineTotal => materialTotal + laborTotal;

  Map<String, dynamic> toMap() => {
        'id': id,
        'project_id': projectId,
        'title': title,
        'area_sqm': areaSqm,
        'waste_percent': wastePercent,
        'unit_name': unitName,
        'coverage_per_unit_sqm': coveragePerUnitSqm,
        'required_units': requiredUnits,
        'material_price_per_unit': materialPricePerUnit,
        'labor_price_per_sqm': laborPricePerSqm,
      };

  factory BoqLineItem.fromMap(Map<String, dynamic> map) => BoqLineItem(
        id: map['id'] as String,
        projectId: map['project_id'] as String,
        title: map['title'] as String,
        areaSqm: (map['area_sqm'] as num).toDouble(),
        wastePercent: (map['waste_percent'] as num).toDouble(),
        unitName: map['unit_name'] as String,
        coveragePerUnitSqm: (map['coverage_per_unit_sqm'] as num).toDouble(),
        requiredUnits: map['required_units'] as int,
        materialPricePerUnit: (map['material_price_per_unit'] as num).toDouble(),
        laborPricePerSqm: (map['labor_price_per_sqm'] as num).toDouble(),
      );
}

class ShopProfile {
  final String shopName;
  final String ownerName;
  final String phone;
  final String address;
  final String taxId;
  final String bankInfo;

  const ShopProfile({
    this.shopName = 'หจก. สมาร์ทบิลด์ การช่าง',
    this.ownerName = 'ผู้จัดการโครงการ',
    this.phone = '08X-XXX-XXXX',
    this.address = 'ระบุที่อยู่ร้าน / สำนักงาน',
    this.taxId = '',
    this.bankInfo = 'ธนาคารกสิกรไทย xxx-x-xxxxx-x',
  });

  Map<String, dynamic> toMap() => {
        'id': 1,
        'shop_name': shopName,
        'owner_name': ownerName,
        'phone': phone,
        'address': address,
        'tax_id': taxId,
        'bank_info': bankInfo,
      };

  factory ShopProfile.fromMap(Map<String, dynamic> map) => ShopProfile(
        shopName: map['shop_name'] as String? ?? 'หจก. สมาร์ทบิลด์ การช่าง',
        ownerName: map['owner_name'] as String? ?? '',
        phone: map['phone'] as String? ?? '',
        address: map['address'] as String? ?? '',
        taxId: map['tax_id'] as String? ?? '',
        bankInfo: map['bank_info'] as String? ?? '',
      );
}

class Quotation {
  final String id;
  final String projectId;
  final String quoteNumber;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final double discountAmount;
  final bool includeVat;
  final int validityDays;
  final String paymentTerms;
  final bool includeDiagram;
  final DateTime issuedDate;

  const Quotation({
    required this.id,
    required this.projectId,
    required this.quoteNumber,
    required this.customerName,
    required this.customerPhone,
    required this.customerAddress,
    this.discountAmount = 0.0,
    this.includeVat = true,
    this.validityDays = 15,
    this.paymentTerms = 'มัดจำ 40% ก่อนเริ่มงาน และชำระส่วนที่เหลือ 60% เมื่อส่งมอบงาน',
    this.includeDiagram = true,
    required this.issuedDate,
  });
}
