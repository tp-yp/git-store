import 'package:flutter/widgets.dart';

import '../core/github_api.dart';
import '../core/translator.dart';

/// Every text in the app, in both languages, side by side.
class S {
  const S(this.he);
  final bool he;

  static S of(BuildContext context) => S(Localizations.localeOf(context).languageCode == 'he');

  String _(String hebrew, String english) => he ? hebrew : english;

  String get appName => 'GitStore';
  String get addRepo => _('הוספת מאגר', 'Add repository');
  String get settings => _('הגדרות', 'Settings');
  String get checkNow => _('בדיקת עדכונים', 'Check for updates');
  String get checking => _('בודק עדכונים…', 'Checking for updates…');
  String get emptyTitle => _('עוד אין כאן מאגרים', 'No repositories yet');
  String get emptyBody => _(
    'מדביקים קישור למאגר בגיטהאב, בוחרים את הקובץ שמתאים למכשיר, ומכאן והלאה כל שחרור חדש יופיע כאן.',
    'Paste a GitHub repository link and pick the file that fits your device. Every new release will show up here.',
  );
  String get linkLabel => _('קישור למאגר', 'Repository link');
  String get linkInvalid => _('זה לא נראה כמו קישור למאגר בגיטהאב', 'That does not look like a GitHub repository link');
  String get alreadyAdded => _('המאגר הזה כבר ברשימה', 'This repository is already on your list');
  String get find => _('חיפוש שחרורים', 'Find releases');
  String get paste => _('הדבקה', 'Paste');
  String get chooseFile => _('בחירת קובץ', 'Choose a file');
  String get chooseFileHint => _(
    'בשחרורים הבאים יורד הקובץ המקביל, גם כשמספר הגרסה בשם משתנה.',
    'Later releases use the matching file, even when the version number in its name changes.',
  );
  String get recommended => _('מתאים למכשיר הזה', 'Fits this device');
  String showAll(int n) => _('הצגת כל הקבצים ($n)', 'Show all files ($n)');
  String get noAssets => _('בשחרור הזה אין קבצים להורדה', 'This release has no files to download');
  String get onlyPrerelease => _('למאגר יש רק גרסאות ניסיון, ולכן הן נכללות.', 'This repository only has pre-releases, so they are included.');
  String get add => _('הוספה', 'Add');
  String get cancel => _('ביטול', 'Cancel');
  String get back => _('חזרה', 'Back');
  String get save => _('שמירה', 'Save');
  String get remove => _('הסרה מהרשימה', 'Remove from list');
  String removeAsk(String n) => _('להסיר את $n מהרשימה?', 'Remove $n from the list?');
  String get removeBody => _('קבצים שכבר ירדו ותוכנות מותקנות יישארו במקומם.', 'Downloaded files and installed apps stay where they are.');
  String get removeShort => _('הסרה', 'Remove');

  String get download => _('הורדה', 'Download');
  String get update => _('עדכון', 'Update');
  String get install => _('התקנה', 'Install');
  String get open => _('פתיחה', 'Open');
  String get retry => _('ניסיון חוזר', 'Try again');
  String get chipNew => _('חדש', 'New');
  String get chipUpdate => _('עדכון זמין', 'Update available');
  String get chipReady => _('ירד ומוכן', 'Downloaded');
  String get chipCurrent => _('מעודכן', 'Up to date');
  String get chipChoose => _('צריך לבחור קובץ', 'Choose a file');
  String get chipUnknown => _('טרם נבדק', 'Not checked yet');
  String get prerelease => _('גרסת ניסיון', 'Pre-release');
  String installedVersion(String v) => _('מותקן: $v', 'Installed: $v');
  String get noMatch => _(
    'בשחרור הזה אין קובץ שתואם לבחירה הקודמת. ייתכן שהוא עוד לא הועלה, או שהשם שלו השתנה.',
    'No file in this release matches your earlier choice. It may not be uploaded yet, or its name has changed.',
  );
  String get notes => _('הערות הגרסה', 'Release notes');
  String get noNotes => _('לשחרור הזה לא נכתבו הערות.', 'This release has no notes.');
  // Translation is into Hebrew, so its texts only show in the Hebrew interface.
  String get translate => _('תרגום לעברית', 'Translate to Hebrew');
  String get translateInGoogle => _('תרגום ב-Google Translate', 'Translate with Google');
  String get translating => _('מתרגם…', 'Translating…');
  String get showOriginal => _('הצגת המקור', 'Show original');
  String get showTranslation => _('הצגת התרגום', 'Show translation');
  String get pasteInGoogle => _('ההערות ארוכות, ולכן הועתקו. נשאר להדביק אותן בדף שנפתח.', 'The notes are long, so they were copied. Paste them in the page that opened.');
  String translatedBy(bool gemini) => gemini
      ? _('תורגם אוטומטית על ידי Google Gemini', 'Translated by Google Gemini')
      : _('תורגם אוטומטית במכשיר על ידי Google Translate', 'Translated on this device by Google Translate');
  String get translation => _('תרגום הערות הגרסה', 'Release note translation');
  String get autoTranslate => _('תרגום אוטומטי לעברית', 'Translate to Hebrew automatically');
  String get autoTranslateSub => _('הערות באנגלית יוצגו מתורגמות, והמקור נשאר בלחיצה', 'English notes are shown translated, with the original one tap away');
  String get autoTranslateNeedsKey => _('במחשב צריך לשם כך מפתח Gemini', 'On a computer this needs a Gemini key');
  String get geminiKey => _('מפתח Gemini (לא חובה)', 'Gemini key (optional)');
  String geminiHelp(bool android) =>
      (android
          ? _('בלי מפתח התרגום נעשה בטלפון עצמו, ובפעם הראשונה יורדים לשם כך קובצי שפה. ', 'Without a key the phone itself translates, after downloading language files once. ')
          : _('בלי מפתח, כפתור התרגום פותח את Google Translate בדפדפן. ', 'Without a key the button opens Google Translate in the browser. ')) +
      _(
        'מפתח אישי של גוגל, שיש לו מסלול חינמי, נותן תרגום טוב יותר. ההערות נשלחות אז לגוגל, ובמסלול החינמי היא רשאית להשתמש בהן, ולכן הוא פחות מתאים למאגרים פרטיים. המפתח נשמר במכשיר הזה בלבד, ללא הצפנה.',
        'A personal Google key, which has a free tier, translates better. The notes are then sent to Google, which may use them on the free tier, so it suits private repositories less. The key is stored on this device only, unencrypted.',
      );
  String get getKey => _('קבלת מפתח', 'Get a key');
  String translateError(TranslateError e) => switch (e) {
    TranslateError.offline => _('לא הצלחתי להגיע לשירות התרגום. כדאי לבדוק את האינטרנט ולנסות שוב.', 'Cannot reach the translation service. Check your connection and try again.'),
    TranslateError.limit => _('נגמרה מכסת התרגום של המפתח. אפשר לנסות מאוחר יותר.', 'The key\'s translation limit is used up. Try again later.'),
    TranslateError.badKey => _('גוגל דחתה את מפתח Gemini. צריך לעדכן אותו בהגדרות.', 'Google rejected the Gemini key. Update it in Settings.'),
    TranslateError.failed => _('התרגום לא הצליח. אפשר לנסות שוב.', 'The translation failed. You can try again.'),
  };
  String get file => _('הקובץ שנבחר', 'Chosen file');
  String get change => _('החלפה', 'Change');
  String get autoDownload => _('הורדה אוטומטית', 'Download automatically');
  String get autoDownloadSub => _('כל שחרור חדש יורד לבד ומחכה להתקנה', 'New releases download on their own, ready to install');
  String get notify => _('התראה על שחרור חדש', 'Notify about new releases');
  String get includePre => _('לכלול גרסאות ניסיון', 'Include pre-releases');
  String get openGitHub => _('פתיחה בגיטהאב', 'Open on GitHub');
  String get showFolder => _('הצגה בתיקייה', 'Show in folder');
  String get markInstalled => _('סימון כמותקן', 'Mark as installed');
  String get markNotInstalled => _('סימון כלא מותקן', 'Mark as not installed');
  String get more => _('אפשרויות נוספות', 'More options');
  String get pickOne => _('בחירת מאגר מהרשימה תציג כאן את השחרור האחרון.', 'Pick a repository to see its latest release.');
  String updates(int n) => n == 1 ? _('עדכון אחד זמין', '1 update available') : _('$n עדכונים זמינים', '$n updates available');
  String get allCurrent => _('אין עדכונים חדשים', 'No new updates');

  String get language => _('שפה', 'Language');
  String get theme => _('מראה', 'Appearance');
  String get themeSystem => _('לפי המערכת', 'System');
  String get themeLight => _('בהיר', 'Light');
  String get themeDark => _('כהה', 'Dark');
  String get background => _('פעילות ברקע', 'Run in the background');
  String get backgroundDesktop => _('סגירת החלון משאירה את האפליקציה ליד השעון', 'Closing the window keeps the app in the system tray');
  String get backgroundAndroid => _('בדיקת שחרורים גם כשהאפליקציה סגורה', 'Check for releases while the app is closed');
  String get permTitle => _('כדי שהבדיקה תפעל ברקע', 'So that checks run in the background');
  String get permBody => _(
    'אנדרואיד מגביל אפליקציות סגורות, ואז הבדיקה מתעכבת או לא פועלת. בשני המסכים הבאים המערכת תבקש ממך לאפשר התראות ופעילות ללא הגבלת סוללה.',
    'Android limits closed apps, so checks may be late or never run. On the next two screens the system will ask you to allow notifications and unrestricted battery use.',
  );
  String get permGo => _('המשך', 'Continue');
  String get permLater => _('לא עכשיו', 'Not now');
  String get battery => _('פעילות ללא הגבלת סוללה', 'Unrestricted battery use');
  String get batteryOn => _('מאושר', 'Allowed');
  String get batteryOff => _('לא מאושר, ולכן הבדיקה ברקע עלולה להתעכב מאוד', 'Not allowed, so background checks may be very late');
  String get allow => _('אישור', 'Allow');
  String get lastBackground => _('הבדיקה האחרונה ברקע', 'Last background check');
  String get never => _('עוד לא הייתה', 'None yet');
  String get appSettings => _('הגדרות האפליקציה במערכת', 'System settings for this app');
  String get appSettingsSub => _(
    'בחלק מהמכשירים, כמו Xiaomi, צריך להפעיל גם "הפעלה אוטומטית"',
    'Some phones, such as Xiaomi, also need "Autostart" turned on',
  );
  String get autoStart => _('הפעלה עם הדלקת המחשב', 'Start with the computer');
  String get interval => _('תדירות הבדיקה', 'Check every');
  String hours(int h) => switch (h) {
    1 => _('כל שעה', 'Hour'),
    24 => _('פעם ביום', 'Day'),
    _ => _('כל $h שעות', '$h hours'),
  };
  String get wifiOnly => _('הורדה אוטומטית רק ב-Wi-Fi', 'Download automatically on Wi-Fi only');
  String get deleteOld => _('מחיקת הקובץ הקודם אחרי הורדת חדש', 'Delete the previous file after a new download');
  String get token => _('אסימון גישה לגיטהאב (לא חובה)', 'GitHub access token (optional)');
  String get tokenHelp => _(
    'בלי אסימון גיטהאב מאפשר 60 בדיקות בשעה. אסימון מעלה את המכסה ומאפשר מאגרים פרטיים. הוא נשמר במכשיר הזה בלבד, ללא הצפנה.',
    'Without a token GitHub allows 60 checks an hour. A token raises the limit and allows private repositories. It is stored on this device only, unencrypted.',
  );
  String version(String v) => _('גרסה $v', 'Version $v');
  String get trayOpen => _('פתיחת GitStore', 'Open GitStore');
  String get trayQuit => _('יציאה', 'Quit');

  String notifyTitle(String name) => _('שחרור חדש: $name', 'New release: $name');
  String notifyBody(String tag, bool downloaded) =>
      downloaded ? _('$tag ירד ומוכן להתקנה', '$tag is downloaded and ready to install') : _('$tag זמין להורדה', '$tag is available');
  String notifyMany(int n) => _('$n שחרורים חדשים', '$n new releases');

  String get allowInstall => _('צריך לאשר ל-GitStore להתקין אפליקציות, ואז לחזור וללחוץ שוב על התקנה.', 'Allow GitStore to install apps, then come back and tap Install again.');
  String get openFailed => _('לא הצלחתי לפתוח את הקובץ', 'Could not open the file');

  String lastChecked(DateTime? t) {
    if (t == null) return chipUnknown;
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return _('נבדק עכשיו', 'Checked just now');
    if (d.inMinutes < 60) return _('נבדק לפני ${d.inMinutes} דק׳', 'Checked ${d.inMinutes} min ago');
    if (d.inHours < 24) return _('נבדק לפני ${d.inHours} שע׳', 'Checked ${d.inHours} h ago');
    return _('נבדק לפני ${d.inDays} ימים', 'Checked ${d.inDays} days ago');
  }

  String error(String? kind, {DateTime? retryAt}) {
    final k = ErrorKind.values.where((e) => e.name == kind).firstOrNull ?? ErrorKind.server;
    return switch (k) {
      ErrorKind.offline => _('אין חיבור לגיטהאב. כדאי לבדוק את האינטרנט ולנסות שוב.', 'Cannot reach GitHub. Check your connection and try again.'),
      ErrorKind.notFound => _('המאגר או הקובץ לא נמצאו. אם המאגר פרטי, צריך אסימון גישה בהגדרות.', 'Repository or file not found. Private repositories need an access token in Settings.'),
      ErrorKind.noReleases => _('במאגר הזה עדיין אין שחרורים', 'This repository has no releases yet'),
      ErrorKind.rateLimited => retryAt == null
          ? _('נגמרה מכסת הבדיקות של גיטהאב. אפשר לנסות מאוחר יותר או להוסיף אסימון בהגדרות.', 'GitHub\'s check limit is used up. Try later, or add a token in Settings.')
          : _('נגמרה מכסת הבדיקות של גיטהאב עד ${_clock(retryAt)}. אסימון בהגדרות מעלה אותה.', 'GitHub\'s check limit is used up until ${_clock(retryAt)}. A token in Settings raises it.'),
      ErrorKind.badToken => _('גיטהאב דחה את אסימון הגישה. צריך לעדכן אותו בהגדרות.', 'GitHub rejected the access token. Update it in Settings.'),
      ErrorKind.server => _('גיטהאב החזיר תשובה לא תקינה. אפשר לנסות שוב בעוד כמה דקות.', 'GitHub returned an unexpected answer. Try again in a few minutes.'),
      ErrorKind.corrupt => _('הקובץ שירד לא תואם לקובץ המקורי ולכן נמחק. אפשר להוריד שוב.', 'The download did not match the original file, so it was deleted. Download it again.'),
      ErrorKind.disk => _('לא הצלחתי לשמור את הקובץ. כדאי לבדוק שיש מקום פנוי.', 'Could not save the file. Check that there is free space.'),
    };
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// Wrapped in direction marks so that "6 MB" is not reordered inside Hebrew.
String formatSize(int bytes) => '\u2066${_size(bytes)}\u2069';

String _size(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  final mb = bytes / (1024 * 1024);
  if (mb < 1024) return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}
