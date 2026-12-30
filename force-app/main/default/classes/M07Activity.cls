public with sharing class M07Activity {
    public static void typeActions(List<Mark07_Action__c> rows){
        Map<String,Schema.RecordTypeInfo> types=Mark07_Action__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        Map<Id,Schema.RecordTypeInfo> byId=Mark07_Action__c.SObjectType.getDescribe().getRecordTypeInfosById();
        for(Mark07_Action__c a:rows){
            if(String.isBlank(a.Type__c)){
                String rt=a.RecordTypeId!=null && byId.containsKey(a.RecordTypeId)?byId.get(a.RecordTypeId).getDeveloperName():'Task';
                a.Type__c=rt==null||rt=='Master'?'Task':rt.replace('_',' ');
            }
            String key=a.Type__c.replace(' ','_');
            a.RecordTypeId=types.get(types.containsKey(key)?key:'Definition').getRecordTypeId();
            if(key=='Task'||key=='Long_Term_Task'){
                if(a.Priority__c==null)a.Priority__c='P2';
                if(a.Status__c==null)a.Status__c='Open';
            }
        }
    }
    private static Map<Id,Map<String,List<Object>>> collect(Set<Id> ids){
        Map<Id,Map<String,List<Object>>> result=new Map<Id,Map<String,List<Object>>>();
        for(Id pid:ids)result.put(pid,new Map<String,List<Object>>{'actions'=>new List<Object>(),'knowledge'=>new List<Object>()});
        for(Mark07_Action__c a:[SELECT Profile__c,Name,External_Key__c,Type__c,Details__c,Priority__c,Obstacle__c,Due_Date__c,Status__c,Skill_Key__c,Skill_Status__c,Category__c,Settings_JSON__c,Active__c FROM Mark07_Action__c WHERE Profile__c IN :ids AND Type__c IN ('Task','Long Term Task','Goal','Problem','Learning Implementation','Skill','Daily Task') ORDER BY External_Key__c])
            result.get(a.Profile__c).get('actions').add(a);
        for(Mark07_Knowledge__c k:[SELECT Profile__c,Name,External_Key__c,Type__c,Content__c,Tags_JSON__c,Active__c,Skill_Key__c,Source_URL__c FROM Mark07_Knowledge__c WHERE Profile__c IN :ids ORDER BY External_Key__c])
            result.get(k.Profile__c).get('knowledge').add(k);
        return result;
    }
    public static String current(Id pid){return JSON.serialize(collect(new Set<Id>{pid}).get(pid),true);}
    public static void capture(List<SObject> added,List<SObject> removed){
        Set<Id> ids=new Set<Id>();
        if(added!=null)for(SObject item:added)if(item.getSObjectType()!=Mark07_Action__c.SObjectType||item.get('Type__c')!='Plan'&&item.get('Type__c')!='Notification')ids.add((Id)item.get('Profile__c'));
        if(removed!=null)for(SObject item:removed)if(item.getSObjectType()!=Mark07_Action__c.SObjectType||item.get('Type__c')!='Plan'&&item.get('Type__c')!='Notification')ids.add((Id)item.get('Profile__c'));
        if(ids.isEmpty())return;
        Date dt=Date.today();
        List<Mark07_Profile__c> profiles=[SELECT External_Key__c FROM Mark07_Profile__c WHERE Id IN :ids AND V2_Start_Date__c<=:dt FOR UPDATE];
        if(profiles.isEmpty())return;
        // Only V2-enabled profiles need History snapshots. Avoid collecting other profiles.
        Set<Id> activeIds=new Map<Id,Mark07_Profile__c>(profiles).keySet();
        Map<Id,Mark07_History__c> prior=new Map<Id,Mark07_History__c>();
        for(Mark07_History__c h:[SELECT Id,Profile__c FROM Mark07_History__c WHERE Profile__c IN :activeIds AND Record_Date__c=:dt])prior.put(h.Profile__c,h);
        Map<Id,Map<String,List<Object>>> state=collect(activeIds);
        List<Mark07_History__c> changes=new List<Mark07_History__c>();
        for(Mark07_Profile__c p:profiles){
            Mark07_History__c h=prior.get(p.Id);
            if(h==null)h=new Mark07_History__c(Profile__c=p.Id,Record_Date__c=dt,External_Key__c=M07Api.key(p,'history-'+String.valueOf(dt)),
                Revision__c=0,Daily_XP__c=0,Calculation_Version__c=M07V2Engine.VERSION,Time_Zone__c=UserInfo.getTimeZone().getID(),
                Inputs_JSON__c='{}',Scores_JSON__c=JSON.serialize(new M07V2Engine.Result()));
            h.Activity_JSON__c=JSON.serialize(state.get(p.Id),true);
            changes.add(h);
        }
        upsert changes;
    }
}
