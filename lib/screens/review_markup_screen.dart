import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/cad_export_service.dart';
import '../services/database_service.dart';
import 'boq_calculator_screen.dart';

class ReviewMarkupScreen extends StatefulWidget {
  final Project project;
  final MeasurementRecord measurement;

  const ReviewMarkupScreen({
    super.key,
    required this.project,
    required this.measurement,
  });

  @override
  State<ReviewMarkupScreen> createState() => _ReviewMarkupScreenState();
}

class _ReviewMarkupScreenState extends State<ReviewMarkupScreen> {
  late MeasurementRecord _record;
  late TextEditingController _roomCtrl;
  late TextEditingController _deductionCtrl;

  @override
  void initState() {
    super.initState();
    _record = widget.measurement;
    _roomCtrl = TextEditingController(text: _record.roomName);
    _deductionCtrl = TextEditingController(
      text: _record.deductionAreaSqm.toStringAsFixed(2),
    );
  }

  Future<void> _editSegmentManual(int index) async {
    final ctrl = TextEditingController(
      text: _record.segmentLengthsMeters[index].toStringAsFixed(2),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('แก้ความยาวด้านที่ ${index + 1} (เมตร)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'ระบุค่าจากตลับเมตร / เลเซอร์ (ม.)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('บันทึก')),
        ],
      ),
    );
    if (ok == true) {
      final val = double.tryParse(ctrl.text);
      if (val != null && val > 0) {
        final newSegs = List<double>.from(_record.segmentLengthsMeters);
        newSegs[index] = val;
        // Re-estimate rectangular area if 4 sides
        double newGross = _record.grossAreaSqm;
        if (newSegs.length >= 2 && _record.mode == MeasureMode.area) {
          newGross = newSegs[0] * newSegs[1];
        }
        setState(() {
          _record = _record.copyWith(
            segmentLengthsMeters: newSegs,
            grossAreaSqm: newGross,
            isManualOverride: true,
          );
        });
        await DatabaseService.instance.upsertMeasurement(_record);
      }
    }
  }

  Future<void> _addNoteDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มโน้ตจุดสำคัญหน้างาน'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'เช่น ปลั๊กไฟ, ท่อน้ำดี, ผนังแตกร้าว',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('เพิ่มโน้ต')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      final note = MarkupNote(
        id: const Uuid().v4(),
        relX: 0.5,
        relY: 0.5,
        label: ctrl.text.trim(),
      );
      setState(() {
        _record = _record.copyWith(notes: [..._record.notes, note]);
      });
      await DatabaseService.instance.upsertMeasurement(_record);
    }
  }

  Future<void> _saveChanges() async {
    final deduction = double.tryParse(_deductionCtrl.text) ?? 0.0;
    _record = _record.copyWith(
      roomName: _roomCtrl.text.trim().isEmpty ? 'พื้นที่ที่วัด' : _roomCtrl.text.trim(),
      deductionAreaSqm: deduction,
    );
    await DatabaseService.instance.upsertMeasurement(_record);
  }

  Future<void> _exportDxf() async {
    await _saveChanges();
    final file = await CadExportService.exportMeasurementToDxf(_record);
    await Share.shareXFiles([XFile(file.path)], text: 'ผัง 2D CAD (.DXF) — ${_record.roomName}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ตรวจสอบและปรับแต่งค่าวัด'),
        actions: [
          IconButton(
            tooltip: 'Export 2D CAD (.DXF)',
            onPressed: _exportDxf,
            icon: const Icon(Icons.architecture),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _roomCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อห้อง / โซนหน้างาน',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _metricBox('พื้นที่รวม', '${_record.grossAreaSqm.toStringAsFixed(2)} ตร.ม.'),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metricBox('พื้นที่สุทธิ', '${_record.netAreaSqm.toStringAsFixed(2)} ตร.ม.',
                            highlight: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _deductionCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'หักพื้นที่ช่องประตู / หน้าต่าง (ตร.ม.)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _record = _record.copyWith(
                          deductionAreaSqm: double.tryParse(val) ?? 0.0,
                        );
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ความยาวแต่ละด้าน (แตะเพื่อแก้ตัวเลขทับได้)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < _record.segmentLengthsMeters.length; i++)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                      title: Text('ด้านที่ ${i + 1}'),
                      trailing: Text(
                        '${_record.segmentLengthsMeters[i].toStringAsFixed(2)} ม.',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      onTap: () => _editSegmentManual(i),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('โน้ตหน้างาน (Markup Notes)',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      TextButton.icon(
                        onPressed: _addNoteDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('เพิ่มโน้ต'),
                      ),
                    ],
                  ),
                  if (_record.notes.isEmpty)
                    const Text('ยังไม่มีโน้ตเพิ่มเติม', style: TextStyle(color: Colors.black54))
                  else
                    Wrap(
                      spacing: 8,
                      children: _record.notes
                          .map((n) => Chip(label: Text(n.label)))
                          .toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () async {
              await _saveChanges();
              if (!mounted) return;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BoqCalculatorScreen(
                    project: widget.project,
                    initialAreaSqm: _record.netAreaSqm > 0
                        ? _record.netAreaSqm
                        : _record.totalLengthMeters,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.calculate),
            label: const Text('ไปคำนวณวัสดุ & ราคา (BOQ)'),
          ),
        ),
      ),
    );
  }

  Widget _metricBox(String label, String value, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFEFF6FF) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight ? const Color(0xFF3B82F6) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
