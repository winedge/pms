/// Set by --dart-define-from-file=brands/n2n.json, which the Android build
/// also reads for the app's ID, name and icon. Without it: Accentrix.
const isN2n = String.fromEnvironment('PMS_BRAND') == 'n2n';

const brandCompany = isN2n ? 'N2N Solutions' : 'Accentrix';
const brandName = isN2n ? 'N2N PMS' : 'Accentrix PMS';
const brandLogo = isN2n ? 'assets/logo-n2n.png' : 'assets/logo.png';
const loginLogoSize = isN2n
    ? (width: 136.0, height: 88.0)
    : (width: 190.0, height: 19.0);
const menuLogoSize = isN2n
    ? (width: 93.0, height: 60.0)
    : (width: 210.0, height: 21.0);
