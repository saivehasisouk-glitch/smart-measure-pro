import 'dart:math' as math;
import '../models/app_models.dart';

class BoqSummary {
  final double materialSubtotal;
  final double laborSubtotal;
  final double subtotal;
  final double discount;
  final double vatAmount;
  final double grandTotal;

  const BoqSummary({
    required this.materialSubtotal,
    required this.laborSubtotal,
    required this.subtotal,
    required this.discount,
    required this.vatAmount,
    required this.grandTotal,
  });
}

class BoqCalculatorService {
  static int calculateRequiredUnits({
    required double areaSqm,
    required double coveragePerUnitSqm,
    required double wastePercent,
  }) {
    if (areaSqm <= 0 || coveragePerUnitSqm <= 0) return 0;
    final effectiveArea = areaSqm * (1.0 + (wastePercent / 100.0));
    return (effectiveArea / coveragePerUnitSqm).ceil();
  }

  static BoqSummary summarize({
    required List<BoqLineItem> items,
    double discount = 0.0,
    bool includeVat = true,
    double vatRate = 0.07,
  }) {
    final materialSubtotal =
        items.fold(0.0, (sum, item) => sum + item.materialTotal);
    final laborSubtotal =
        items.fold(0.0, (sum, item) => sum + item.laborTotal);
    final subtotal = materialSubtotal + laborSubtotal;
    final afterDiscount = math.max(0.0, subtotal - discount);
    final vatAmount = includeVat ? afterDiscount * vatRate : 0.0;
    final grandTotal = afterDiscount + vatAmount;

    return BoqSummary(
      materialSubtotal: materialSubtotal,
      laborSubtotal: laborSubtotal,
      subtotal: subtotal,
      discount: discount,
      vatAmount: vatAmount,
      grandTotal: grandTotal,
    );
  }
}
