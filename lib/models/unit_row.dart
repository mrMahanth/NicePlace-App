num? unitNum(String text) {
  final d = double.tryParse(text.trim());
  if (d == null) return null;
  return d == d.truncateToDouble() ? d.toInt() : d;
}

String unitFmt(dynamic v) {
  if (v == null) return '';
  final d = double.tryParse(v.toString());
  if (d == null) return v.toString();
  return d == d.truncateToDouble() ? d.toInt().toString() : d.toString();
}

const unitPriceSuffix = {
  'per_day': '/day',
  'per_month': '/month',
  'per_year': '/year',
  'per_sqft': '/sq.ft.',
  'per_katha': '/katha',
};

/// Project ka ek unit: purana (server par) ya naya (abhi sirf phone mein)
class UnitRow {
  int? existingId;
  String status;
  String unitNumber;
  String title;
  String purpose; // 'rent' ya 'sale' (project jaisa)
  String priceUnit;
  String rent, security, maintenance, total, rate, booking;
  bool rentNeg, securityNeg, maintenanceNeg, totalNeg, rateNeg, bookingNeg;
  List<String> subTypeCodes;
  List<String> suitableForCodes;
  Map<String, dynamic> attributes; // {id: "value" ya {value, unit}} (server wala format)
  bool dirty;

  UnitRow({
    this.existingId,
    this.status = 'draft',
    this.unitNumber = '',
    this.title = '',
    this.purpose = 'rent',
    this.priceUnit = 'per_month',
    this.rent = '',
    this.security = '',
    this.maintenance = '',
    this.total = '',
    this.rate = '',
    this.booking = '',
    this.rentNeg = false,
    this.securityNeg = false,
    this.maintenanceNeg = false,
    this.totalNeg = false,
    this.rateNeg = false,
    this.bookingNeg = false,
    List<String>? subTypeCodes,
    List<String>? suitableForCodes,
    Map<String, dynamic>? attributes,
    this.dirty = false,
  })  : subTypeCodes = subTypeCodes ?? [],
        suitableForCodes = suitableForCodes ?? [],
        attributes = attributes ?? {};

  bool get isExisting => existingId != null;

  String? problem() {
    if (isExisting) {
      if (title.trim().isEmpty) return 'Title is required';
    } else if (unitNumber.trim().isEmpty) {
      return 'Unit number/name is required';
    }
    if (purpose == 'rent' && rent.trim().isEmpty) return 'Rent amount is required';
    if (purpose != 'rent' && total.trim().isEmpty) return 'Total price is required';
    return null;
  }

  String get priceLabel {
    if (purpose == 'rent') {
      return rent.trim().isEmpty ? 'Rent not set' : 'Rs. $rent${unitPriceSuffix[priceUnit] ?? ''}';
    }
    return total.trim().isEmpty ? 'Price not set' : 'Rs. $total';
  }

  Map<String, dynamic> pricingJson({bool withPurpose = true}) => {
        if (withPurpose) 'listing_type': purpose,
        'price_unit': priceUnit,
        'rent_amount': unitNum(rent),
        'rent_negotiable': rentNeg,
        'security_deposit': unitNum(security),
        'security_deposit_negotiable': securityNeg,
        'maintenance_amount': unitNum(maintenance),
        'maintenance_negotiable': maintenanceNeg,
        'total_price': unitNum(total),
        'total_price_negotiable': totalNeg,
        'rate_per_unit': unitNum(rate),
        'rate_per_unit_negotiable': rateNeg,
        'booking_price': unitNum(booking),
        'booking_price_negotiable': bookingNeg,
      };

  Map<String, dynamic> toBulkJson() => {
        'unit_number': unitNumber.trim(),
        'attributes': attributes,
        'sub_type_codes': subTypeCodes,
        'suitable_for_codes': suitableForCodes,
        ...pricingJson(),
      };

  // phone mein save karne (aur "kuch badla ya nahi" jaanchne) ke liye
  Map<String, dynamic> toStore() => {
        'existingId': existingId,
        'status': status,
        'unitNumber': unitNumber,
        'title': title,
        'purpose': purpose,
        'priceUnit': priceUnit,
        'rent': rent,
        'security': security,
        'maintenance': maintenance,
        'total': total,
        'rate': rate,
        'booking': booking,
        'rentNeg': rentNeg,
        'securityNeg': securityNeg,
        'maintenanceNeg': maintenanceNeg,
        'totalNeg': totalNeg,
        'rateNeg': rateNeg,
        'bookingNeg': bookingNeg,
        'sub': subTypeCodes,
        'suit': suitableForCodes,
        'attributes': attributes,
      };

  factory UnitRow.fromStore(Map<String, dynamic> m) => UnitRow(
        existingId: m['existingId'] as int?,
        status: (m['status'] ?? 'draft').toString(),
        unitNumber: (m['unitNumber'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        purpose: (m['purpose'] ?? 'rent').toString(),
        priceUnit: (m['priceUnit'] ?? 'per_month').toString(),
        rent: (m['rent'] ?? '').toString(),
        security: (m['security'] ?? '').toString(),
        maintenance: (m['maintenance'] ?? '').toString(),
        total: (m['total'] ?? '').toString(),
        rate: (m['rate'] ?? '').toString(),
        booking: (m['booking'] ?? '').toString(),
        rentNeg: m['rentNeg'] == true,
        securityNeg: m['securityNeg'] == true,
        maintenanceNeg: m['maintenanceNeg'] == true,
        totalNeg: m['totalNeg'] == true,
        rateNeg: m['rateNeg'] == true,
        bookingNeg: m['bookingNeg'] == true,
        subTypeCodes: List<String>.from((m['sub'] as List<dynamic>? ?? []).map((e) => e.toString())),
        suitableForCodes: List<String>.from((m['suit'] as List<dynamic>? ?? []).map((e) => e.toString())),
        attributes: Map<String, dynamic>.from((m['attributes'] as Map?) ?? {}),
      );

  factory UnitRow.fromProperty(Map<String, dynamic> p) {
    final attrs = <String, dynamic>{};
    for (final av in (p['attribute_values'] as List<dynamic>? ?? [])) {
      if (av is! Map || av['attribute_definition'] == null) continue;
      final v = (av['value'] ?? '').toString();
      if (v.isEmpty) continue;
      final u = (av['unit_value'] ?? '').toString();
      attrs['${av['attribute_definition']}'] = u.isEmpty ? v : {'value': v, 'unit': u};
    }
    final purpose = (p['purpose'] ?? p['listing_type'] ?? 'rent').toString();
    final unit = (p['price_unit'] ?? '').toString();
    return UnitRow(
      existingId: p['id'] as int?,
      status: (p['status'] ?? 'draft').toString(),
      title: (p['title'] ?? '').toString(),
      purpose: purpose == 'sale' ? 'sale' : 'rent',
      priceUnit: unit.isEmpty ? (purpose == 'sale' ? 'per_sqft' : 'per_month') : unit,
      rent: unitFmt(p['rent_amount']),
      security: unitFmt(p['security_deposit']),
      maintenance: unitFmt(p['maintenance_amount']),
      total: unitFmt(p['total_price']),
      rate: unitFmt(p['rate_per_unit']),
      booking: unitFmt(p['booking_price']),
      rentNeg: p['rent_negotiable'] == true,
      securityNeg: p['security_deposit_negotiable'] == true,
      maintenanceNeg: p['maintenance_negotiable'] == true,
      totalNeg: p['total_price_negotiable'] == true,
      rateNeg: p['rate_per_unit_negotiable'] == true,
      bookingNeg: p['booking_price_negotiable'] == true,
      attributes: attrs,
    );
  }

  /// Duplicate hamesha NAYA draft unit hota hai, khali unit number ke saath
  UnitRow duplicate() => UnitRow(
        status: 'draft',
        unitNumber: '',
        title: '',
        purpose: purpose,
        priceUnit: priceUnit,
        rent: rent,
        security: security,
        maintenance: maintenance,
        total: total,
        rate: rate,
        booking: booking,
        rentNeg: rentNeg,
        securityNeg: securityNeg,
        maintenanceNeg: maintenanceNeg,
        totalNeg: totalNeg,
        rateNeg: rateNeg,
        bookingNeg: bookingNeg,
        subTypeCodes: [...subTypeCodes],
        suitableForCodes: [...suitableForCodes],
        attributes: Map<String, dynamic>.from(attributes),
      );
}