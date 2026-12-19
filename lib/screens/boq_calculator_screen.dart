import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/boq_calculator_service.dart';
import '../services/database_service.dart';
import 'quotation_builder_screen.dart';

class BoqCalculatorScreen extends StatefulWidget {
  final Project project;
  final double initialAreaSqm;

  const BoqCalculatorScreen({
    super.key,
    required this.project,
    this.initialAreaSqm = 16.0,
  });

  @override
  State<BoqCalculatorScreen> createState() => _BoqCalculatorScreenState();
}

class _BoqCalculatorScreenState extends State<BoqCalculatorScreen> {
  List<MaterialTemplate> _templates = [];
  List<BoqLineItem> _items = [];
  MaterialTemplate? _selectedTpl;

  late TextEditingController _areaCtrl;
  double _wastePercent = 10.0;
  final _fmt = NumberFormat('#,##0.00');

  @override
  void initState() {
    super.initState();
    _areaCtrl = TextEditingController(text: widget.initialAreaSqm.toStringAsFixed(2));
    _loadData();
  }

  Future<void> _loadData() async {
    final tpls = await DatabaseService.instance.getMaterialTemplates();
    final items = await DatabaseService.instance.getBoqItems(widget.project.id);
    if (mounted) {
      setState(() {
        _templates = tpls;
        _items = items;
        if (tpls.isNotEmpty) {
          _selectedTpl = tpls.first;
          _wastePercent = tpls.first.defaultWastePercent;
        }
      });
    }
  }

  Future<void> _addLineItem() async {
    final tpl = _selectedTpl;
    if (tpl == null) return;
    final area = double.tryParse(_areaCtrl.text) ?? 0.0;
    if (area <= 0) return;

    final units = BoqCalculatorService.calculateRequiredUnits(
      areaSqm: area,
      coveragePerUnitSqm: tpl.coveragePerUnitSqm,
      wastePercent: _wastePercent,
    );

    final item = BoqLineItem(
      id: const Uuid().v4(),
      projectId: widget.project.id,
      title: tpl.name,
      areaSqm: area,
      wastePercent: _wastePercent,
      unitName: tpl.unitName,
      coveragePerUnitSqm: tpl.coveragePerUnitSqm,
      requiredUnits: units,
      materialPricePerUnit: tpl.materialPricePerUnit,
      laborPricePerSqm: tpl.laborPricePerSqm,
    );

    await DatabaseService.instance.upsertBoqItem(item);
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final summary = BoqCalculatorService.summarize(items: _items, includeVat: true);

    return Scaffold(
      appBar: AppBar(title: const Text('คำนวณวัสดุและราคา (BOQ)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('เพิ่มรายการวัสดุและค่าแรง',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<MaterialTemplate>(
                    value: _selectedTpl,
                    decoration: const InputDecoration(
                      labelText: 'เลือกประเภทงาน / วัสดุ',
                      border: OutlineInputBorder(),
                    ),
                    items: _templates
                        .map((t) => DropdownMenuItem(value: t, child: Text(t.name)))
                        .toList(),
                    onChanged: (t) {
                      if (t != null) {
                        setState(() {
                          _selectedTpl = t;
                          _wastePercent = t.defaultWastePercent;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _areaCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'พื้นที่หน้างาน (ตร.ม.)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text('เผื่อเศษตัด/เสียหาย: ${_wastePercent.toStringAsFixed(0)}%'),
                      Expanded(
                        child: Slider(
                          value: _wastePercent,
                          min: 0,
                          max: 20,
                          divisions: 20,
                          onChanged: (v) => setState(() => _wastePercent = v),
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: _addLineItem,
                    icon: const Icon(Icons.add),
                    label: const Text('เพิ่มลงตาราง BOQ'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('ยังไม่มีรายการใน BOQ กดเพิ่มรายการด้านบนได้เลย')),
            )
          else
            ..._items.map(
              (item) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'พื้นที่ ${item.areaSqm.toStringAsFixed(2)} ตร.ม. • ต้องใช้ ${item.requiredUnits} ${item.unitName}\n'
                    'ค่าของ ฿${_fmt.format(item.materialTotal)} + ค่าแรง ฿${_fmt.format(item.laborTotal)}',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('฿${_fmt.format(item.lineTotal)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      GestureDetector(
                        onTap: () async {
                          await DatabaseService.instance.deleteBoqItem(item.id);
                          _loadData();
                        },
                        child: const Text('ลบ', style: TextStyle(color: Colors.red, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            color: const Color(0xFFEFF6FF),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _sumRow('รวมค่าวัสดุ', '฿${_fmt.format(summary.materialSubtotal)}'),
                  _sumRow('รวมค่าแรง', '฿${_fmt.format(summary.laborSubtotal)}'),
                  _sumRow('VAT 7%', '฿${_fmt.format(summary.vatAmount)}'),
                  const Divider(),
                  _sumRow('ยอดสุทธิรวมภาษี', '฿${_fmt.format(summary.grandTotal)}', bold: true),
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
            onPressed: _items.isEmpty
                ? null
                : () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => QuotationBuilderScreen(
                          project: widget.project,
                          boqItems: _items,
                        ),
                      ),
                    );
                  },
            icon: const Icon(Icons.description_outlined),
            label: const Text('สร้างใบเสนอราคา PDF'),
          ),
        ),
      ),
    );
  }

  Widget _sumRow(String label, String val, {bool bold = false}) {
    final st = TextStyle(
      fontWeight: bold ? FontWeight.bold : FontWeight.normal,
      fontSize: bold ? 16 : 14,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: st), Text(val, style: st)],
      ),
    );
  }
}
