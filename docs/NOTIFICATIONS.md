# MARK 07 in-app notifications
The existing reminder scheduler remains active; it creates profile-scoped inbox records only.
The notification bell refreshes while the app is open. No external transport or device token is required.
Existing enabled channels are interpreted as inbox; Off remains Off.
Plan notices commit with the receipt and removal of the completed plan. Reading a notice never deletes an unrelated plan.
External device/test API methods are retired (HTTP 410). No schema or fields are deleted.
