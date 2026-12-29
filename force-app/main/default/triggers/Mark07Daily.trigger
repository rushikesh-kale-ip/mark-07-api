trigger Mark07Daily on Mark07_Daily__c(before insert,before update,after insert,after update,before delete){
    if(Trigger.isDelete)M07V2Store.protectDaily(Trigger.old);
    else M07V2Store.dailyChange(Trigger.new,Trigger.oldMap,Trigger.isBefore);
}
