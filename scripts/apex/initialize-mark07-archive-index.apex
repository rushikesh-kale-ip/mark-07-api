// Run after deploying V2.4.3 as the linked profile owner with admin access.
// Copies only calculation metadata from existing archives; never deletes any rows.
Integer indexedDays=M07Storage.initializeWriteIndex();
System.debug(LoggingLevel.WARN,'MARK07 archive calculation index ready: '+indexedDays+' days.');
