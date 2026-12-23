import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Version Checker admin'**
  String get appTitle;

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Version Checker admin'**
  String get signInTitle;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get email;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'Browser default'**
  String get languageSystem;

  /// No description provided for @navDashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get navDashboard;

  /// No description provided for @navDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get navDevices;

  /// No description provided for @navPackages.
  ///
  /// In en, this message translates to:
  /// **'Package search'**
  String get navPackages;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @loadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load: {error}'**
  String loadFailed(String error);

  /// No description provided for @cardDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get cardDevices;

  /// No description provided for @cardReported24h.
  ///
  /// In en, this message translates to:
  /// **'Reported in the last 24 h'**
  String get cardReported24h;

  /// No description provided for @cardStale.
  ///
  /// In en, this message translates to:
  /// **'Stopped reporting'**
  String get cardStale;

  /// No description provided for @cardStaleHint.
  ///
  /// In en, this message translates to:
  /// **'No report for {hours} h or more'**
  String cardStaleHint(int hours);

  /// No description provided for @cardNeverReported.
  ///
  /// In en, this message translates to:
  /// **'{count} never reported'**
  String cardNeverReported(int count);

  /// No description provided for @cardWithOutdated.
  ///
  /// In en, this message translates to:
  /// **'With updates available'**
  String get cardWithOutdated;

  /// No description provided for @cardWithEol.
  ///
  /// In en, this message translates to:
  /// **'With end-of-life software'**
  String get cardWithEol;

  /// No description provided for @vulnDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices with vulnerabilities'**
  String get vulnDevicesTitle;

  /// No description provided for @topOutdatedTitle.
  ///
  /// In en, this message translates to:
  /// **'Packages most often out of date'**
  String get topOutdatedTitle;

  /// No description provided for @devicesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 device} other{{count} devices}}'**
  String devicesCount(int count);

  /// No description provided for @osTitle.
  ///
  /// In en, this message translates to:
  /// **'Operating systems'**
  String get osTitle;

  /// No description provided for @agentTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent versions'**
  String get agentTitle;

  /// No description provided for @noData.
  ///
  /// In en, this message translates to:
  /// **'No data yet'**
  String get noData;

  /// No description provided for @noDevicesYet.
  ///
  /// In en, this message translates to:
  /// **'No device has enrolled yet. Issue an enrollment token in Settings, then run version_checker enroll on each computer.'**
  String get noDevicesYet;

  /// No description provided for @searchHostname.
  ///
  /// In en, this message translates to:
  /// **'Search host names'**
  String get searchHostname;

  /// No description provided for @allOs.
  ///
  /// In en, this message translates to:
  /// **'All OSes'**
  String get allOs;

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @filterAttention.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get filterAttention;

  /// No description provided for @filterOutdated.
  ///
  /// In en, this message translates to:
  /// **'Updates available'**
  String get filterOutdated;

  /// No description provided for @filterEol.
  ///
  /// In en, this message translates to:
  /// **'End of life'**
  String get filterEol;

  /// No description provided for @filterVuln.
  ///
  /// In en, this message translates to:
  /// **'Vulnerable'**
  String get filterVuln;

  /// No description provided for @filterStale.
  ///
  /// In en, this message translates to:
  /// **'Stopped reporting'**
  String get filterStale;

  /// No description provided for @filterFailed.
  ///
  /// In en, this message translates to:
  /// **'Check failed'**
  String get filterFailed;

  /// No description provided for @colHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get colHost;

  /// No description provided for @colOs.
  ///
  /// In en, this message translates to:
  /// **'OS'**
  String get colOs;

  /// No description provided for @colLastReport.
  ///
  /// In en, this message translates to:
  /// **'Last report'**
  String get colLastReport;

  /// No description provided for @colAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get colAgent;

  /// No description provided for @colPackages.
  ///
  /// In en, this message translates to:
  /// **'Packages'**
  String get colPackages;

  /// No description provided for @colOutdated.
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get colOutdated;

  /// No description provided for @colEol.
  ///
  /// In en, this message translates to:
  /// **'EOL'**
  String get colEol;

  /// No description provided for @colVulns.
  ///
  /// In en, this message translates to:
  /// **'Vulnerabilities'**
  String get colVulns;

  /// No description provided for @colName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get colName;

  /// No description provided for @colSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get colSource;

  /// No description provided for @colInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get colInstalled;

  /// No description provided for @colLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest'**
  String get colLatest;

  /// No description provided for @colStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get colStatus;

  /// No description provided for @never.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get never;

  /// No description provided for @agentOutdatedTip.
  ///
  /// In en, this message translates to:
  /// **'Older than the newest agent reporting to this admin'**
  String get agentOutdatedTip;

  /// No description provided for @pageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {pages} · {total} total'**
  String pageOf(int page, int pages, int total);

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @statusUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get statusUpToDate;

  /// No description provided for @statusOutdated.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get statusOutdated;

  /// No description provided for @statusEol.
  ///
  /// In en, this message translates to:
  /// **'End of life'**
  String get statusEol;

  /// No description provided for @statusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get statusUnknown;

  /// No description provided for @deviceEnrolled.
  ///
  /// In en, this message translates to:
  /// **'Enrolled {date}'**
  String deviceEnrolled(String date);

  /// No description provided for @deviceLastReport.
  ///
  /// In en, this message translates to:
  /// **'Last report {time}'**
  String deviceLastReport(String time);

  /// No description provided for @deviceAgent.
  ///
  /// In en, this message translates to:
  /// **'Agent {version}'**
  String deviceAgent(String version);

  /// No description provided for @deleteDevice.
  ///
  /// In en, this message translates to:
  /// **'Delete device'**
  String get deleteDevice;

  /// No description provided for @deleteDeviceConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete {host}? Its device token stops working; it must enroll again to report.'**
  String deleteDeviceConfirm(String host);

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @noReportYet.
  ///
  /// In en, this message translates to:
  /// **'This device has not reported yet.'**
  String get noReportYet;

  /// No description provided for @allSources.
  ///
  /// In en, this message translates to:
  /// **'All sources'**
  String get allSources;

  /// No description provided for @packageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 package} other{{count} packages}}'**
  String packageCount(int count);

  /// No description provided for @copyUpgrade.
  ///
  /// In en, this message translates to:
  /// **'Copy update command: {command}'**
  String copyUpgrade(String command);

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @checkedAt.
  ///
  /// In en, this message translates to:
  /// **'Checked {time}'**
  String checkedAt(String time);

  /// No description provided for @vulnDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Vulnerabilities in {name} {version} ({count})'**
  String vulnDialogTitle(String name, String version, int count);

  /// No description provided for @fixedIn.
  ///
  /// In en, this message translates to:
  /// **'Fixed in {version}'**
  String fixedIn(String version);

  /// No description provided for @notFixed.
  ///
  /// In en, this message translates to:
  /// **'Not fixed yet'**
  String get notFixed;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @searchName.
  ///
  /// In en, this message translates to:
  /// **'Package name'**
  String get searchName;

  /// No description provided for @exactMatch.
  ///
  /// In en, this message translates to:
  /// **'Exact name'**
  String get exactMatch;

  /// No description provided for @versionCondition.
  ///
  /// In en, this message translates to:
  /// **'Version (e.g. <20, >=1.2.3)'**
  String get versionCondition;

  /// No description provided for @statusAny.
  ///
  /// In en, this message translates to:
  /// **'Any status'**
  String get statusAny;

  /// No description provided for @vulnId.
  ///
  /// In en, this message translates to:
  /// **'CVE / OSV ID'**
  String get vulnId;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search the packages on every device by name, version range, status or vulnerability ID.'**
  String get searchHint;

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get noResults;

  /// No description provided for @truncated.
  ///
  /// In en, this message translates to:
  /// **'Too many matches; only the first part was checked. Narrow the search.'**
  String get truncated;

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @tenantName.
  ///
  /// In en, this message translates to:
  /// **'Organization name'**
  String get tenantName;

  /// No description provided for @staleAfterHours.
  ///
  /// In en, this message translates to:
  /// **'Hours without a report before a device counts as stopped'**
  String get staleAfterHours;

  /// No description provided for @retentionDays.
  ///
  /// In en, this message translates to:
  /// **'Days to keep reports'**
  String get retentionDays;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get saved;

  /// No description provided for @invalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number'**
  String get invalidNumber;

  /// No description provided for @enrollTokens.
  ///
  /// In en, this message translates to:
  /// **'Enrollment tokens'**
  String get enrollTokens;

  /// No description provided for @enrollTokensHint.
  ///
  /// In en, this message translates to:
  /// **'A computer uses an enrollment token once, to register. Revoking a token stops new enrollments; devices already enrolled keep reporting.'**
  String get enrollTokensHint;

  /// No description provided for @newToken.
  ///
  /// In en, this message translates to:
  /// **'Issue token'**
  String get newToken;

  /// No description provided for @tokenLabel.
  ///
  /// In en, this message translates to:
  /// **'Label (e.g. laptops)'**
  String get tokenLabel;

  /// No description provided for @expiresInDays.
  ///
  /// In en, this message translates to:
  /// **'Valid for (days, empty = no limit)'**
  String get expiresInDays;

  /// No description provided for @issue.
  ///
  /// In en, this message translates to:
  /// **'Issue'**
  String get issue;

  /// No description provided for @tokenIssuedTitle.
  ///
  /// In en, this message translates to:
  /// **'Enrollment token issued'**
  String get tokenIssuedTitle;

  /// No description provided for @tokenIssuedBody.
  ///
  /// In en, this message translates to:
  /// **'Copy it now. It will not be shown again.'**
  String get tokenIssuedBody;

  /// No description provided for @enrollCommand.
  ///
  /// In en, this message translates to:
  /// **'Run this on each computer:'**
  String get enrollCommand;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @revoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke'**
  String get revoke;

  /// No description provided for @revokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Revoke the token \"{label}\"? Computers can no longer enroll with it.'**
  String revokeConfirm(String label);

  /// No description provided for @tokenRevoked.
  ///
  /// In en, this message translates to:
  /// **'Revoked'**
  String get tokenRevoked;

  /// No description provided for @tokenExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get tokenExpired;

  /// No description provided for @tokenActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get tokenActive;

  /// No description provided for @tokenUsed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Not used yet} =1{Used once} other{Used {count} times}}'**
  String tokenUsed(int count);

  /// No description provided for @tokenCreated.
  ///
  /// In en, this message translates to:
  /// **'Issued {date} by {who}'**
  String tokenCreated(String date, String who);

  /// No description provided for @tokenExpires.
  ///
  /// In en, this message translates to:
  /// **'valid until {date}'**
  String tokenExpires(String date);

  /// No description provided for @noTokens.
  ///
  /// In en, this message translates to:
  /// **'No enrollment tokens yet'**
  String get noTokens;

  /// No description provided for @users.
  ///
  /// In en, this message translates to:
  /// **'Administrators'**
  String get users;

  /// No description provided for @addUser.
  ///
  /// In en, this message translates to:
  /// **'Add administrator'**
  String get addUser;

  /// No description provided for @role.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get role;

  /// No description provided for @roleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner: everything, including administrators'**
  String get roleOwner;

  /// No description provided for @roleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin: tokens, devices and settings'**
  String get roleAdmin;

  /// No description provided for @roleViewer.
  ///
  /// In en, this message translates to:
  /// **'Viewer: view only'**
  String get roleViewer;

  /// No description provided for @passwordMin.
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters'**
  String get passwordMin;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @removeUser.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get removeUser;

  /// No description provided for @removeUserConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {email} from the administrators?'**
  String removeUserConfirm(String email);

  /// No description provided for @you.
  ///
  /// In en, this message translates to:
  /// **'you'**
  String get you;

  /// No description provided for @auditLog.
  ///
  /// In en, this message translates to:
  /// **'Activity log'**
  String get auditLog;

  /// No description provided for @viewerReadOnly.
  ///
  /// In en, this message translates to:
  /// **'You have view-only access.'**
  String get viewerReadOnly;

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get justNow;

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{n} min ago'**
  String minutesAgo(int n);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{n} h ago'**
  String hoursAgo(int n);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String daysAgo(int count);

  /// No description provided for @sourceErrorsTitle.
  ///
  /// In en, this message translates to:
  /// **'Sources that could not be checked'**
  String get sourceErrorsTitle;

  /// No description provided for @osVersionLine.
  ///
  /// In en, this message translates to:
  /// **'{os} · {version}'**
  String osVersionLine(String os, String version);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
