import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../models/app_models.dart';
import '../services/database_service.dart';
import 'ar_measure_screen.dart';
import 'boq_calculator_screen.dart';
import 'price_library_screen.dart';
import 'review_markup_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Project> _projects = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  Future<void> _loadProjects() async {
    setState(() => _loading = true);
    final list = await DatabaseService.instance.getProjects();
    if (mounted) {
      setState(() {
        _projects = list;
        _loading = false;
      });
    }
  }

  Future<void> _startQuickMeasure() async {
    final now = DateTime.now();
    final quickProject = Project(
      id: const Uuid().v4(),
      name: 'งานวัดด่วน ${DateFormat('dd/MM HH:mm').format(now)}',
      customerName: 'ลูกค้าทั่วไป',
      createdAt: now,
      updatedAt: now,
    );
    await DatabaseService.instance.upsertProject(quickProject);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ArMeasureScreen(project: quickProject),
      ),
    );
    _loadProjects();
  }

  Future<void> _createProjectDialog() async {
    final nameCtrl = TextEditingController();
    final custCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('สร้างโปรเจกต์ใหม่'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'ชื่อโปรเจกต์ (เช่น รีโนเวทห้องครัว)'),
            ),
            TextField(
              controller: custCtrl,
              decoration: const InputDecoration(labelText: 'ชื่อลูกค้า'),
            ),
            TextField(
              controller: phoneCtrl,
              decoration: const InputDecoration(labelText: 'เบอร์โทรลูกค้า'),
              keyboardType: TextInputType.phone,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('สร้างและเริ่มวัด')),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      final now = DateTime.now();
      final proj = Project(
        id: const Uuid().v4(),
        name: nameCtrl.text.trim(),
        customerName: custCtrl.text.trim().isEmpty ? 'ลูกค้าทั่วไป' : custCtrl.text.trim(),
        customerPhone: phoneCtrl.text.trim(),
        createdAt: now,
        updatedAt: now,
      );
      await DatabaseService.instance.upsertProject(proj);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ArMeasureScreen(project: proj)),
      );
      _loadProjects();
    }
  }

  Future<void> _openProject(Project project) async {
    final measurements = await DatabaseService.instance.getMeasurements(project.id);
    if (!mounted) return;
    if (measurements.isEmpty) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ArMeasureScreen(project: project)),
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewMarkupScreen(
            project: project,
            measurement: measurements.first,
          ),
        ),
      );
    }
    _loadProjects();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SmartMeasure Pro',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'คลังราคาวัสดุ & ข้อมูลร้าน',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PriceLibraryScreen()),
              );
            },
          ),
          IconButton(
            tooltip: 'สร้างโปรเจกต์ใหม่',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: _createProjectDialog,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _projects.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  onRefresh: _loadProjects,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                    itemCount: _projects.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final proj = _projects[i];
                      return Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          title: Text(proj.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${proj.customerName} • อัปเดต ${DateFormat('dd/MM/yy HH:mm').format(proj.updatedAt)}',
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Chip(
                                label: Text(proj.status.labelTh, style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                              ),
                              IconButton(
                                icon: const Icon(Icons.calculate_outlined),
                                tooltip: 'คำนวณ BOQ',
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BoqCalculatorScreen(project: proj),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          onTap: () => _openProject(proj),
                        ),
                      );
                    },
                  ),
                ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _startQuickMeasure,
        icon: const Icon(Icons.camera_alt_rounded),
        label: const Text('วัดด่วนด้วยกล้อง AR', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.straighten_rounded, size: 72, color: Colors.blue.shade700),
            const SizedBox(height: 16),
            const Text(
              'พร้อมวัดหน้างานใน 1 แตะ',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'แพนกล้องเพื่อวัดระยะและพื้นที่แบบเรียลไทม์ คำนวณวัสดุ BOQ และออกใบเสนอราคา PDF ได้ทันที',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}
