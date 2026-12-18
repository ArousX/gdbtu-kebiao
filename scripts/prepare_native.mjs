/**
 * Idempotent native patcher for Android & iOS after `flutter create`.
 * Configures:
 *  - Android minSdk=21, multiDex, coreLibraryDesugaring (for flutter_local_notifications)
 *  - Android 2x2 NextClassWidgetProvider & 4x2 TodayListWidgetProvider + XML layouts
 *  - AndroidManifest permissions, app label ("广工商课表"), widget & boot receivers
 *  - iOS display name
 */
import fs from 'node:fs';
import path from 'node:path';

const rootDir = path.resolve(import.meta.dirname, '..');

function copyDirRecursive(src, dst) {
  if (!fs.existsSync(src)) return;
  fs.mkdirSync(dst, { recursive: true });
  for (const entry of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, entry.name);
    const d = path.join(dst, entry.name);
    if (entry.isDirectory()) {
      copyDirRecursive(s, d);
    } else {
      fs.copyFileSync(s, d);
    }
  }
}

function patchAndroidGradle() {
  const groovyPath = path.join(rootDir, 'android/app/build.gradle');
  const ktsPath = path.join(rootDir, 'android/app/build.gradle.kts');
  const isKts = fs.existsSync(ktsPath);
  const gradlePath = isKts ? ktsPath : groovyPath;

  if (!fs.existsSync(gradlePath)) {
    throw new Error(`Android build.gradle not found at ${gradlePath}`);
  }

  let content = fs.readFileSync(gradlePath, 'utf8');

  // 1. Ensure minSdk >= 23 (required by flutter_secure_storage)
  content = content
    .replace(/minSdk\s*=\s*flutter\.minSdkVersion/g, 'minSdk = 23')
    .replace(/minSdkVersion\s+flutter\.minSdkVersion/g, 'minSdkVersion 23');

  // 2. Enable coreLibraryDesugaring inside compileOptions
  if (!content.includes('coreLibraryDesugaringEnabled') && !content.includes('isCoreLibraryDesugaringEnabled')) {
    const flag = isKts
      ? '        isCoreLibraryDesugaringEnabled = true\n'
      : '        coreLibraryDesugaringEnabled true\n';
    content = content.replace(/compileOptions\s*\{/, `compileOptions {\n${flag}`);
  }

  // 3. Enable multiDexEnabled inside defaultConfig
  if (!content.includes('multiDexEnabled')) {
    const flag = isKts
      ? '        multiDexEnabled = true\n'
      : '        multiDexEnabled true\n';
    content = content.replace(/defaultConfig\s*\{/, `defaultConfig {\n${flag}`);
  }

  // 4. Attach ProGuard / R8 keep rules for Release builds (prevents ScheduledNotificationReceiver Gson crash)
  const proguardSrc = path.join(rootDir, 'native/android/proguard-rules.pro');
  const proguardDst = path.join(rootDir, 'android/app/proguard-rules.pro');
  if (fs.existsSync(proguardSrc)) {
    fs.copyFileSync(proguardSrc, proguardDst);
  }
  if (!content.includes('proguard-rules.pro')) {
    const pgLine = isKts
      ? '            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")\n'
      : "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'\n";
    if (/release\s*\{/.test(content)) {
      content = content.replace(/release\s*\{/, `release {\n${pgLine}`);
    }
  }

  // 5. Configure permanent Release Keystore signing when android/key.properties is present
  const keyPropsPath = path.join(rootDir, 'android/key.properties');
  if (fs.existsSync(keyPropsPath) && !content.includes('keystoreProperties')) {
    if (isKts) {
      const ktsHeader = `val keystoreProperties = java.util.Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) {
        load(java.io.FileInputStream(f))
    }
}

`;
      const ktsSigning = `    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }
    buildTypes {`;
      content = content.replace(/^android\s*\{/m, `${ktsHeader}android {`);
      content = content.replace(/buildTypes\s*\{/, ktsSigning);
      content = content.replace(
        /signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)/,
        'signingConfig = signingConfigs.getByName("release")'
      );
    } else {
      const groovyHeader = `def keystoreProperties = new java.util.Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new java.io.FileInputStream(keystorePropertiesFile))
}

`;
      const groovySigning = `    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null
            storePassword keystoreProperties['storePassword']
        }
    }
    buildTypes {`;
      content = content.replace(/^android\s*\{/m, `${groovyHeader}android {`);
      content = content.replace(/buildTypes\s*\{/, groovySigning);
      content = content.replace(
        /signingConfig\s*=?\s*signingConfigs\.debug/,
        'signingConfig = signingConfigs.release'
      );
    }
    console.log('Configured permanent Release Keystore signing from android/key.properties');
  }

  // 6. Add desugar_jdk_libs dependency
  if (!content.includes('desugar_jdk_libs')) {
    const depLine = isKts
      ? '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
      : "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n";
    content += depLine;
  }

  fs.writeFileSync(gradlePath, content, 'utf8');
  console.log(`Patched ${path.relative(rootDir, gradlePath)}`);
}

function patchAndroidManifest() {
  const manifestPath = path.join(rootDir, 'android/app/src/main/AndroidManifest.xml');
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`AndroidManifest.xml not found at ${manifestPath}`);
  }

  let xml = fs.readFileSync(manifestPath, 'utf8');

  // App display name & disallow ADB/cloud backup of local preferences
  xml = xml.replace(/android:label="[^"]*"/, 'android:label="GClass 课刻"');
  if (!xml.includes('android:allowBackup=')) {
    xml = xml.replace('<application', '<application\n        android:allowBackup="false"');
  } else {
    xml = xml.replace(/android:allowBackup="[^"]*"/, 'android:allowBackup="false"');
  }

  // Permissions before <application
  const perms = [
    'android.permission.INTERNET',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.VIBRATE',
    'android.permission.WAKE_LOCK',
    'android.permission.SCHEDULE_EXACT_ALARM',
    'android.permission.USE_EXACT_ALARM',
    'android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
    'android.permission.REQUEST_INSTALL_PACKAGES',
    'android.permission.READ_CALENDAR',
    'android.permission.WRITE_CALENDAR',
  ];
  const permBlock = perms
    .filter((p) => !xml.includes(p))
    .map((p) => `    <uses-permission android:name="${p}" />`)
    .join('\n');
  if (permBlock) {
    xml = xml.replace('<application', `${permBlock}\n    <application`);
  }

  // Widget & notification boot receivers before </application>
  if (!xml.includes('NextClassWidgetProvider')) {
    const receivers = `
        <receiver
            android:name=".NextClassWidgetProvider"
            android:exported="true"
            android:label="@string/widget_next_name">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data
                android:name="android.appwidget.provider"
                android:resource="@xml/widget_next_class_info" />
        </receiver>

        <receiver
            android:name=".TodayListWidgetProvider"
            android:exported="true"
            android:label="@string/widget_list_name">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data
                android:name="android.appwidget.provider"
                android:resource="@xml/widget_today_list_info" />
        </receiver>

        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
            </intent-filter>
        </receiver>

        <receiver
            android:exported="false"
            android:name=".ClassReminderReceiver" />
        <receiver
            android:exported="false"
            android:name=".ReminderBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>

        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="\${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths" />
        </provider>
`;
    xml = xml.replace('</application>', `${receivers}    </application>`);
  }

  // Ensure WidgetRefreshReceiver is registered (even on pre-patched manifests)
  if (!xml.includes('WidgetRefreshReceiver')) {
    const widgetRefreshReceiver = `
        <receiver
            android:exported="false"
            android:name=".WidgetRefreshReceiver">
            <intent-filter>
                <action android:name="com.arousx.gdbtu_kebiao.ACTION_WIDGET_REFRESH" />
                <action android:name="android.intent.action.DATE_CHANGED" />
                <action android:name="android.intent.action.TIME_CHANGED" />
                <action android:name="android.intent.action.TIMEZONE_CHANGED" />
            </intent-filter>
        </receiver>
`;
    xml = xml.replace('</application>', `${widgetRefreshReceiver}    </application>`);
  }

  fs.writeFileSync(manifestPath, xml, 'utf8');
  console.log('Patched android/app/src/main/AndroidManifest.xml');
}

function copyAndroidWidgets() {
  const ktDst = path.join(
    rootDir,
    'android/app/src/main/kotlin/com/arousx/gdbtu_kebiao'
  );
  copyDirRecursive(path.join(rootDir, 'native/android/kotlin'), ktDst);
  copyDirRecursive(
    path.join(rootDir, 'native/android/res'),
    path.join(rootDir, 'android/app/src/main/res')
  );
  console.log('Copied Android Kotlin widget providers & XML resources');
}

function patchIosPlist() {
  const plistPath = path.join(rootDir, 'ios/Runner/Info.plist');
  if (!fs.existsSync(plistPath)) return;
  let plist = fs.readFileSync(plistPath, 'utf8');
  plist = plist.replace(
    /<key>CFBundleDisplayName<\/key>\s*<string>[^<]*<\/string>/,
    '<key>CFBundleDisplayName</key>\n\t<string>GClass 课刻</string>'
  );
  fs.writeFileSync(plistPath, plist, 'utf8');
  console.log('Patched ios/Runner/Info.plist');
}

function copyIosIcons() {
  const src = path.join(rootDir, 'native/ios/AppIcon.appiconset');
  const dst = path.join(rootDir, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
  if (!fs.existsSync(src) || !fs.existsSync(path.join(rootDir, 'ios/Runner'))) return;
  copyDirRecursive(src, dst);
  console.log('Copied iOS AppIcon set');
}

function removeDefaultWidgetTest() {
  const widgetTest = path.join(rootDir, 'test/widget_test.dart');
  if (fs.existsSync(widgetTest)) {
    fs.unlinkSync(widgetTest);
    console.log('Removed auto-generated test/widget_test.dart');
  }
}

removeDefaultWidgetTest();
copyAndroidWidgets();
patchAndroidGradle();
patchAndroidManifest();
patchIosPlist();
copyIosIcons();
console.log('Native preparation complete!');
