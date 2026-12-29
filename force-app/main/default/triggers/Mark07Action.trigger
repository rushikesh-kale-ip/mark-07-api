trigger Mark07Action on Mark07_Action__c(before insert,before update,after insert,after update,after delete,after undelete){
    if(Trigger.isBefore)M07Activity.typeActions(Trigger.new);
    else M07Activity.capture(Trigger.new,Trigger.old);
}
