public with sharing class M07ReminderSchedule implements Schedulable {
    public void execute(SchedulableContext ctx){
        // A single scheduled job per personal-profile owner; avoid overlapping queues.
        Id actor=UserInfo.getUserId();
        if([SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name IN ('M07ReminderJob','M07Delivery') AND CreatedById=:actor AND Status IN ('Queued','Preparing','Processing','Holding')]==0)
            System.enqueueJob(new M07ReminderJob());
    }
}