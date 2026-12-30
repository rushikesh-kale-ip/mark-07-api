// Run as the linked profile user after configuration. Uses that user's timezone.
String name='MARK07 reminders '+UserInfo.getUserId();
System.assertEquals(0,[SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name=:name AND State!='DELETED'],'Reminder schedule already exists');
System.schedule(name,'0 0 0,3,6,9,12,15,18,21 * * ?',new M07ReminderSchedule());
