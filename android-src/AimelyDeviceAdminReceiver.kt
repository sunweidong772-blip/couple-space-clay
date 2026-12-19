package com.xiaofangkuai.couple_space

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

// 设备管理员: 只申请 force-lock 一项策略 (见 workflow 生成的 res/xml/device_admin.xml),
// 仅用于 Ta 远程锁屏, 不能擦除数据/改密码
class AimelyDeviceAdminReceiver : DeviceAdminReceiver() {
    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        DeviceEvents.enqueue(context, "device_admin_enabled")
    }

    override fun onDisabled(context: Context, intent: Intent) {
        super.onDisabled(context, intent)
        DeviceEvents.enqueue(context, "device_admin_disabled")
    }
}
