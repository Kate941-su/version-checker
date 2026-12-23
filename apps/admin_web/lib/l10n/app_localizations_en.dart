// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Version Checker admin';

  @override
  String get signInTitle => 'Sign in to Version Checker admin';

  @override
  String get email => 'Email address';

  @override
  String get password => 'Password';

  @override
  String get signIn => 'Sign in';

  @override
  String get signOut => 'Sign out';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'Browser default';

  @override
  String get navDashboard => 'Dashboard';

  @override
  String get navDevices => 'Devices';

  @override
  String get navPackages => 'Package search';

  @override
  String get navSettings => 'Settings';

  @override
  String get retry => 'Retry';

  @override
  String get refresh => 'Refresh';

  @override
  String loadFailed(String error) {
    return 'Could not load: $error';
  }

  @override
  String get cardDevices => 'Devices';

  @override
  String get cardReported24h => 'Reported in the last 24 h';

  @override
  String get cardStale => 'Stopped reporting';

  @override
  String cardStaleHint(int hours) {
    return 'No report for $hours h or more';
  }

  @override
  String cardNeverReported(int count) {
    return '$count never reported';
  }

  @override
  String get cardWithOutdated => 'With updates available';

  @override
  String get cardWithEol => 'With end-of-life software';

  @override
  String get vulnDevicesTitle => 'Devices with vulnerabilities';

  @override
  String get topOutdatedTitle => 'Packages most often out of date';

  @override
  String devicesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices',
      one: '1 device',
    );
    return '$_temp0';
  }

  @override
  String get osTitle => 'Operating systems';

  @override
  String get agentTitle => 'Agent versions';

  @override
  String get noData => 'No data yet';

  @override
  String get noDevicesYet =>
      'No device has enrolled yet. Issue an enrollment token in Settings, then run version_checker enroll on each computer.';

  @override
  String get searchHostname => 'Search host names';

  @override
  String get allOs => 'All OSes';

  @override
  String get filterAll => 'All';

  @override
  String get filterAttention => 'Needs attention';

  @override
  String get filterOutdated => 'Updates available';

  @override
  String get filterEol => 'End of life';

  @override
  String get filterVuln => 'Vulnerable';

  @override
  String get filterStale => 'Stopped reporting';

  @override
  String get filterFailed => 'Check failed';

  @override
  String get colHost => 'Host';

  @override
  String get colOs => 'OS';

  @override
  String get colLastReport => 'Last report';

  @override
  String get colAgent => 'Agent';

  @override
  String get colPackages => 'Packages';

  @override
  String get colOutdated => 'Updates';

  @override
  String get colEol => 'EOL';

  @override
  String get colVulns => 'Vulnerabilities';

  @override
  String get colName => 'Name';

  @override
  String get colSource => 'Source';

  @override
  String get colInstalled => 'Installed';

  @override
  String get colLatest => 'Latest';

  @override
  String get colStatus => 'Status';

  @override
  String get never => 'Never';

  @override
  String get agentOutdatedTip =>
      'Older than the newest agent reporting to this admin';

  @override
  String pageOf(int page, int pages, int total) {
    return 'Page $page of $pages · $total total';
  }

  @override
  String get previous => 'Previous';

  @override
  String get next => 'Next';

  @override
  String get statusUpToDate => 'Up to date';

  @override
  String get statusOutdated => 'Update available';

  @override
  String get statusEol => 'End of life';

  @override
  String get statusUnknown => 'Unknown';

  @override
  String deviceEnrolled(String date) {
    return 'Enrolled $date';
  }

  @override
  String deviceLastReport(String time) {
    return 'Last report $time';
  }

  @override
  String deviceAgent(String version) {
    return 'Agent $version';
  }

  @override
  String get deleteDevice => 'Delete device';

  @override
  String deleteDeviceConfirm(String host) {
    return 'Delete $host? Its device token stops working; it must enroll again to report.';
  }

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get noReportYet => 'This device has not reported yet.';

  @override
  String get allSources => 'All sources';

  @override
  String packageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count packages',
      one: '1 package',
    );
    return '$_temp0';
  }

  @override
  String copyUpgrade(String command) {
    return 'Copy update command: $command';
  }

  @override
  String get copied => 'Copied';

  @override
  String checkedAt(String time) {
    return 'Checked $time';
  }

  @override
  String vulnDialogTitle(String name, String version, int count) {
    return 'Vulnerabilities in $name $version ($count)';
  }

  @override
  String fixedIn(String version) {
    return 'Fixed in $version';
  }

  @override
  String get notFixed => 'Not fixed yet';

  @override
  String get close => 'Close';

  @override
  String get searchName => 'Package name';

  @override
  String get exactMatch => 'Exact name';

  @override
  String get versionCondition => 'Version (e.g. <20, >=1.2.3)';

  @override
  String get statusAny => 'Any status';

  @override
  String get vulnId => 'CVE / OSV ID';

  @override
  String get search => 'Search';

  @override
  String get searchHint =>
      'Search the packages on every device by name, version range, status or vulnerability ID.';

  @override
  String get noResults => 'No matches';

  @override
  String get truncated =>
      'Too many matches; only the first part was checked. Narrow the search.';

  @override
  String get settingsGeneral => 'General';

  @override
  String get tenantName => 'Organization name';

  @override
  String get staleAfterHours =>
      'Hours without a report before a device counts as stopped';

  @override
  String get retentionDays => 'Days to keep reports';

  @override
  String get save => 'Save';

  @override
  String get saved => 'Saved';

  @override
  String get invalidNumber => 'Enter a whole number';

  @override
  String get enrollTokens => 'Enrollment tokens';

  @override
  String get enrollTokensHint =>
      'A computer uses an enrollment token once, to register. Revoking a token stops new enrollments; devices already enrolled keep reporting.';

  @override
  String get newToken => 'Issue token';

  @override
  String get tokenLabel => 'Label (e.g. laptops)';

  @override
  String get expiresInDays => 'Valid for (days, empty = no limit)';

  @override
  String get issue => 'Issue';

  @override
  String get tokenIssuedTitle => 'Enrollment token issued';

  @override
  String get tokenIssuedBody => 'Copy it now. It will not be shown again.';

  @override
  String get enrollCommand => 'Run this on each computer:';

  @override
  String get copy => 'Copy';

  @override
  String get revoke => 'Revoke';

  @override
  String revokeConfirm(String label) {
    return 'Revoke the token \"$label\"? Computers can no longer enroll with it.';
  }

  @override
  String get tokenRevoked => 'Revoked';

  @override
  String get tokenExpired => 'Expired';

  @override
  String get tokenActive => 'Active';

  @override
  String tokenUsed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Used $count times',
      one: 'Used once',
      zero: 'Not used yet',
    );
    return '$_temp0';
  }

  @override
  String tokenCreated(String date, String who) {
    return 'Issued $date by $who';
  }

  @override
  String tokenExpires(String date) {
    return 'valid until $date';
  }

  @override
  String get noTokens => 'No enrollment tokens yet';

  @override
  String get users => 'Administrators';

  @override
  String get addUser => 'Add administrator';

  @override
  String get role => 'Role';

  @override
  String get roleOwner => 'Owner: everything, including administrators';

  @override
  String get roleAdmin => 'Admin: tokens, devices and settings';

  @override
  String get roleViewer => 'Viewer: view only';

  @override
  String get passwordMin => 'At least 10 characters';

  @override
  String get add => 'Add';

  @override
  String get removeUser => 'Remove';

  @override
  String removeUserConfirm(String email) {
    return 'Remove $email from the administrators?';
  }

  @override
  String get you => 'you';

  @override
  String get auditLog => 'Activity log';

  @override
  String get viewerReadOnly => 'You have view-only access.';

  @override
  String get justNow => 'just now';

  @override
  String minutesAgo(int n) {
    return '$n min ago';
  }

  @override
  String hoursAgo(int n) {
    return '$n h ago';
  }

  @override
  String daysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get sourceErrorsTitle => 'Sources that could not be checked';

  @override
  String osVersionLine(String os, String version) {
    return '$os · $version';
  }
}
