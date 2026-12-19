import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/app_models.dart';

/// Exports measured 2D room geometry to true-scale AutoCAD DXF and BOQ to CSV.
class CadExportService {
  static Future<File> exportMeasurementToDxf(MeasurementRecord record) async {
    final sb = StringBuffer();
    sb.writeln('0\nSECTION\n2\nHEADER\n9\n\$INSUNITS\n70\n6\n0\nENDSEC');
    sb.writeln('0\nSECTION\n2\nENTITIES');

    final pts = record.points;
    if (pts.length >= 2) {
      final isClosed = record.mode == MeasureMode.area && pts.length >= 3;
      sb.writeln('0\nLWPOLYLINE\n8\nROOM_OUTLINE');
      sb.writeln('90\n${pts.length}');
      sb.writeln('70\n${isClosed ? 1 : 0}');
      for (final p in pts) {
        sb.writeln('10\n${p.x.toStringAsFixed(4)}');
        sb.writeln('20\n${p.z.toStringAsFixed(4)}');
      }

      // Add segment dimension labels at midpoints
      for (int i = 0; i < record.segmentLengthsMeters.length; i++) {
        final p1 = pts[i];
        final p2 = pts[(i + 1) % pts.length];
        final midX = (p1.x + p2.x) / 2.0;
        final midY = (p1.z + p2.z) / 2.0;
        final len = record.segmentLengthsMeters[i].toStringAsFixed(2);
        sb.writeln('0\nTEXT\n8\nDIMENSIONS');
        sb.writeln('10\n${midX.toStringAsFixed(4)}');
        sb.writeln('20\n${midY.toStringAsFixed(4)}');
        sb.writeln('40\n0.15');
        sb.writeln('1\n$len m');
      }
    }

    sb.writeln('0\nENDSEC\n0\nEOF');

    final dir = await getTemporaryDirectory();
    final safeName = record.roomName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/plan_${safeName}_${record.id.substring(0, 6)}.dxf');
    return file.writeAsString(sb.toString());
  }

  static Future<File> exportBoqToCsv(
    Project project,
    List<BoqLineItem> items,
  ) async {
    final sb = StringBuffer();
    sb.writeln('Item,Area (sqm),Waste (%),Units,Unit Name,Material Price,Labor/sqm,Material Total,Labor Total,Line Total');
    for (final item in items) {
      sb.writeln(
        '"${item.title}",${item.areaSqm.toStringAsFixed(2)},${item.wastePercent.toStringAsFixed(1)},'
        '${item.requiredUnits},"${item.unitName}",${item.materialPricePerUnit.toStringAsFixed(2)},'
        '${item.laborPricePerSqm.toStringAsFixed(2)},${item.materialTotal.toStringAsFixed(2)},'
        '${item.laborTotal.toStringAsFixed(2)},${item.lineTotal.toStringAsFixed(2)}',
      );
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/boq_${project.id.substring(0, 6)}.csv');
    return file.writeAsString(sb.toString());
  }
}
