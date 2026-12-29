trigger Mark07Knowledge on Mark07_Knowledge__c(after insert,after update,after delete,after undelete){
    M07Activity.capture(Trigger.new,Trigger.old);
}
