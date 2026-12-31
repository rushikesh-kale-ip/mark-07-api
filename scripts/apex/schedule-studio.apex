// Use only if no MARK 07 reminder job exists. The storage schedule is independent.
String jobName='MARK07 reminders '+UserInfo.getUserId();
System.assertEquals('Asia/Kolkata',UserInfo.getTimeZone().getID(),'Set the scheduler user to India time first');
System.assertEquals(0,[SELECT COUNT() FROM CronTrigger WHERE (CronJobDetail.Name LIKE 'MARK07 reminders%' OR CronJobDetail.Name='MARK07 Notification Scheduler') AND State!='DELETED'],'Check existing reminder schedules');
System.schedule(jobName,'0 0 9-21 * * ?',new M07ReminderSchedule());
