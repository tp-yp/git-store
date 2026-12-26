package io.github.tpyp.apk_installer;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;

import androidx.annotation.NonNull;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Installs APK files with the system's installer sessions, which report how it really ended. */
public class ApkInstallerPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private static final String TAG = "GitStore";
    private static final String DONE = "io.github.tpyp.apk_installer.DONE.";

    private final Handler main = new Handler(Looper.getMainLooper());
    private Context context;
    private MethodChannel channel;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "apk_installer");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "apkInfo": {
                PackageInfo info = context.getPackageManager().getPackageArchiveInfo((String) call.argument("path"), 0);
                if (info == null) {
                    result.success(null);
                    return;
                }
                Map<String, Object> m = new HashMap<>();
                m.put("package", info.packageName);
                m.put("version", code(info));
                result.success(m);
                return;
            }
            case "installedVersion":
                try {
                    result.success(code(context.getPackageManager().getPackageInfo((String) call.argument("package"), 0)));
                } catch (PackageManager.NameNotFoundException e) {
                    result.success(null);
                }
                return;
            case "canUpdateSilently":
                result.success(Build.VERSION.SDK_INT >= 31);
                return;
            case "allowed":
                result.success(allowed());
                return;
            case "askAllowed":
                askAllowed();
                result.success(null);
                return;
            case "uninstall":
                start(new Intent(Intent.ACTION_DELETE, Uri.parse("package:" + call.argument("package"))));
                result.success(null);
                return;
            case "install":
                install(new File((String) call.argument("path")), Boolean.TRUE.equals(call.argument("silent")), result);
                return;
            default:
                result.notImplemented();
        }
    }

    private static long code(PackageInfo info) {
        return Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
    }

    private boolean allowed() {
        return Build.VERSION.SDK_INT < 26 || context.getPackageManager().canRequestPackageInstalls();
    }

    private void askAllowed() {
        if (Build.VERSION.SDK_INT < 26) return;
        start(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + context.getPackageName())));
    }

    private void start(Intent intent) {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
    }

    /**
     * Answers "installed", "permission", "user" (silent only: the system wants a person to confirm),
     * "cancelled", "conflict" (signed with another key) or "failed".
     */
    private void install(File apk, boolean silent, MethodChannel.Result result) {
        if (!allowed()) {
            if (!silent) askAllowed();
            result.success("permission");
            return;
        }
        if (silent && Build.VERSION.SDK_INT < 31) {
            result.success("user");
            return;
        }
        new Thread(() -> {
            PackageInstaller installer = context.getPackageManager().getPackageInstaller();
            int id = -1;
            try {
                PackageInstaller.SessionParams params =
                        new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                params.setSize(apk.length());
                if (silent) {
                    params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
                }
                id = installer.createSession(params);
                try (PackageInstaller.Session session = installer.openSession(id)) {
                    try (InputStream in = new FileInputStream(apk);
                         OutputStream out = session.openWrite("base.apk", 0, apk.length())) {
                        byte[] buffer = new byte[1 << 16];
                        for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
                        session.fsync(out);
                    }
                    String action = DONE + id;
                    listen(action, id, silent, result);
                    int flags = PendingIntent.FLAG_UPDATE_CURRENT
                            | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
                    Intent done = new Intent(action).setPackage(context.getPackageName());
                    session.commit(PendingIntent.getBroadcast(context, id, done, flags).getIntentSender());
                }
            } catch (IOException | RuntimeException e) {
                Log.w(TAG, "Could not hand the APK to the installer", e);
                if (id >= 0) abandon(installer, id);
                main.post(() -> answer(result, "failed"));
            }
        }).start();
    }

    private void listen(String action, int id, boolean silent, MethodChannel.Result result) {
        BroadcastReceiver receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context c, Intent intent) {
                int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
                if (status == PackageInstaller.STATUS_PENDING_USER_ACTION && !silent) {
                    Intent confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT);
                    if (confirm != null) {
                        start(confirm);
                        return;
                    }
                }
                context.unregisterReceiver(this);
                String answer;
                switch (status) {
                    case PackageInstaller.STATUS_SUCCESS:
                        answer = "installed";
                        break;
                    case PackageInstaller.STATUS_PENDING_USER_ACTION:
                        abandon(context.getPackageManager().getPackageInstaller(), id);
                        answer = "user";
                        break;
                    case PackageInstaller.STATUS_FAILURE_ABORTED:
                        answer = "cancelled";
                        break;
                    case PackageInstaller.STATUS_FAILURE_CONFLICT:
                        answer = "conflict";
                        break;
                    default:
                        answer = "failed";
                }
                Log.i(TAG, "Install: " + answer + " " + intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE));
                answer(result, answer);
            }
        };
        IntentFilter filter = new IntentFilter(action);
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED);
        } else {
            context.registerReceiver(receiver, filter);
        }
    }

    private static void abandon(PackageInstaller installer, int id) {
        try {
            installer.abandonSession(id);
        } catch (RuntimeException e) {
            // Already over.
        }
    }

    /** A second answer to one call throws; an install that failed twice must not crash the app. */
    private static void answer(MethodChannel.Result result, String value) {
        try {
            result.success(value);
        } catch (IllegalStateException e) {
            Log.w(TAG, "Answered twice", e);
        }
    }
}
