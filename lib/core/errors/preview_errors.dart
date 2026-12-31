/// Typed errors for the public-preview data source. The UI maps each kind
/// to a localized, user-friendly message instead of showing raw HTTP noise.
class PreviewError implements Exception {
  /// no_preview | private_or_not_found | rate_limited | network | markup_drift
  final String kind;
  final String detail;

  PreviewError(this.kind, this.detail);

  @override
  String toString() => 'PreviewError($kind): $detail';
}

class PreviewErrorKinds {
  static const String noPreview = 'no_preview';
  static const String privateOrNotFound = 'private_or_not_found';
  static const String rateLimited = 'rate_limited';
  static const String network = 'network';
  static const String markupDrift = 'markup_drift';

  const PreviewErrorKinds._();
}
