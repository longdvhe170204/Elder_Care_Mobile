package com.eldercare.mobile

import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import androidx.annotation.RequiresApi
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

/**
 * Hiện thông báo đẩy tới khi app chạy nền hoặc tắt (009 FR-016). FCM tự hiện thì không đặt được nhóm: từ Android 16, khay còn
 * một thông báo của app thì hệ điều hành tự gom, tắt tiếng và không hiện banner của thông báo mới, kể cả Khẩn cấp. Lớp này
 * hiện thay, mỗi kênh một nhóm có thông báo tóm tắt; nhóm và mã giống banner lúc app đang mở (`FirebasePushMessaging`).
 * Bấm vào vẫn do firebase_messaging xử lý theo `google.message_id`.
 */
class GroupedMessagingService : FlutterFirebaseMessagingService() {

    override fun handleIntent(intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && show(intent)) {
            intent.putExtra(NO_UI, "1")
        }
        super.handleIntent(intent)
    }

    /** `false`: để FCM xử lý như cũ (không phải thông báo, app đang mở, kênh chưa tạo). */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun show(intent: Intent): Boolean {
        val extras = intent.extras ?: return false
        val message = RemoteMessage(extras)
        val notification = message.notification ?: return false
        val messageId = message.messageId ?: return false
        val manager = getSystemService(NotificationManager::class.java)
        val channel = manager.getNotificationChannel(notification.channelId ?: GENERAL) ?: return false
        if (isForeground()) return false

        val id = message.data["notificationId"]?.toIntOrNull() ?: messageId.hashCode()
        val group = "eldercare.${channel.id}"
        manager.notify(
            if (channel.id == URGENT) URGENT_SUMMARY_ID else GENERAL_SUMMARY_ID,
            Notification.Builder(this, channel.id)
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle(channel.name)
                .setContentIntent(open(0, null))
                .setAutoCancel(true)
                .setGroup(group)
                .setGroupSummary(true)
                .setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
                .build(),
        )
        manager.notify(
            id,
            Notification.Builder(this, channel.id)
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle(notification.title)
                .setContentText(notification.body)
                .setContentIntent(open(id, messageId))
                .setAutoCancel(true)
                // FCM giao lại cùng một thông báo thì không kêu lần nữa
                .setOnlyAlertOnce(true)
                .setGroup(group)
                .build(),
        )
        return true
    }

    private fun open(requestCode: Int, messageId: String?): PendingIntent {
        val launch = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        if (messageId != null) launch.putExtra("google.message_id", messageId)
        return PendingIntent.getActivity(
            this,
            requestCode,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Cùng cách xét với FCM, firebase_messaging: máy khóa thì coi như app không mở. */
    private fun isForeground(): Boolean {
        if (getSystemService(KeyguardManager::class.java).isKeyguardLocked) return false
        val processes = getSystemService(ActivityManager::class.java).runningAppProcesses ?: return false
        return processes.any {
            it.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND && it.processName == packageName
        }
    }

    private companion object {
        /** Khóa của FCM: không tự hiện thông báo. */
        const val NO_UI = "gcm.n.noui"
        const val URGENT = "urgent"
        const val GENERAL = "general"

        // Trùng `_urgentSummaryId`, `_generalSummaryId` ở push_messaging.dart
        const val URGENT_SUMMARY_ID = -1
        const val GENERAL_SUMMARY_ID = -2
    }
}
