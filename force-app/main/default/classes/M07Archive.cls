public with sharing class M07Archive {
    // One indexed day per profile. Archive writes never share a transaction with normal DML.
    @TestVisible private static Boolean forbidRead=false;
    @TestVisible private static Map<String,Mark07_Archive__b> fake=new Map<String,Mark07_Archive__b>();
    public static final String FIELDS='Id,Profile__c,External_Key__c,Record_Date__c,Calculation_Version__c,Time_Zone__c,Revision__c,Last_Request_Id__c,Last_Request_Hash__c,Inputs_JSON__c,Scores_JSON__c,XP_JSON__c,Tasks_JSON__c,Achievements_JSON__c,Financial_JSON__c,Daily_XP__c,Saved_Amount__c,Daily_Strain__c,Finalized__c,Work_Logged__c,Work_Excluded__c,Activity_JSON__c,AI_Summary__c';
    public static Mark07_Archive__b encode(Mark07_History__c h){
        Mark07_History__c summary=new Mark07_History__c(Record_Date__c=h.Record_Date__c,Daily_XP__c=h.Daily_XP__c,
            Daily_Strain__c=h.Daily_Strain__c,Saved_Amount__c=h.Saved_Amount__c,Finalized__c=h.Finalized__c,
            Work_Logged__c=h.Work_Logged__c,Work_Excluded__c=h.Work_Excluded__c);
        Mark07_History__c detail=new Mark07_History__c(Profile__c=h.Profile__c,External_Key__c=h.External_Key__c,
            Calculation_Version__c=h.Calculation_Version__c,Time_Zone__c=h.Time_Zone__c,Revision__c=h.Revision__c,
            AI_Summary__c=(String)h.getPopulatedFieldsAsMap().get('AI_Summary__c'),Last_Request_Id__c=h.Last_Request_Id__c,Last_Request_Hash__c=h.Last_Request_Hash__c);
        return new Mark07_Archive__b(Person__c=String.valueOf(h.Profile__c),Day_Key__c=String.valueOf(h.Record_Date__c),
            Summary__c=JSON.serialize(summary),Detail__c=JSON.serialize(detail),Inputs__c=h.Inputs_JSON__c,
            Scores__c=h.Scores_JSON__c,Tasks__c=h.Tasks_JSON__c,Activity__c=h.Activity_JSON__c,
            Awards__c=h.Achievements_JSON__c,Money__c=h.Financial_JSON__c,Experience__c=h.XP_JSON__c);
    }
    public static void store(List<Mark07_Archive__b> batch){
        if(batch.isEmpty())return;
        M07Api.require(!Trigger.isExecuting,'Archive writes must run outside triggers');
        if(Test.isRunningTest()){
            for(Mark07_Archive__b a:batch)fake.put(a.Person__c+a.Day_Key__c,a);
            return;
        }
        for(Database.SaveResult r:Database.insertImmediate(batch))
            M07Api.require(r.isSuccess(),'Archive failed. Retain history and retry.');
    }
    private static Mark07_History__c decode(Mark07_Archive__b a,String mode){
        Mark07_History__c h=(Mark07_History__c)JSON.deserialize(a.Summary__c,Mark07_History__c.class);
        M07Api.require(String.valueOf(h.Record_Date__c)==a.Day_Key__c,'Invalid archive date');
        if(mode=='index')return h;
        h.Scores_JSON__c=a.Scores__c;
        if(mode=='scores')return h;
        Mark07_History__c detail=(Mark07_History__c)JSON.deserialize(a.Detail__c,Mark07_History__c.class);
        M07Api.require(String.valueOf(detail.Profile__c)==a.Person__c,'Invalid archive profile');
        for(String key:detail.getPopulatedFieldsAsMap().keySet())h.put(key,detail.get(key));
        h.Inputs_JSON__c=a.Inputs__c;h.XP_JSON__c=a.Experience__c;h.Tasks_JSON__c=a.Tasks__c;
        h.Activity_JSON__c=a.Activity__c;h.Achievements_JSON__c=a.Awards__c;h.Financial_JSON__c=a.Money__c;
        return h;
    }
    // Read only indexed keys for the storage dashboard, never deserialize snapshot payloads.
    // A capped result is a lower bound, not the org-wide Big Object record count.
    public static Map<String,Object> countDays(Id pid){
        M07Api.require(!Trigger.isExecuting && !forbidRead,'Archive reads must run outside write paths');
        String ownerKey=String.valueOf(pid);
        Integer cap=10001,count=0;
        if(Test.isRunningTest()){
            for(Mark07_Archive__b a:fake.values()){
                if(a.Person__c==ownerKey && count<cap)count++;
            }
        }else{
            List<Mark07_Archive__b> keys=Database.query('SELECT Day_Key__c FROM Mark07_Archive__b WHERE Person__c=:ownerKey LIMIT :cap');
            count=keys.size();
        }
        return new Map<String,Object>{'days'=>Math.min(count,10000),'atLeast'=>count>=cap};
    }
    public static List<Mark07_History__c> read(Id pid,Date first,Date last,Integer cap,String mode){
        M07Api.require(!Trigger.isExecuting && !forbidRead,'Archive reads must run outside write paths');
        List<Mark07_History__c> result=new List<Mark07_History__c>();
        if(first==null||first>last)return result;
        String ownerKey=String.valueOf(pid),lo=String.valueOf(first),hi=String.valueOf(last);
        List<Mark07_Archive__b> batch;
        if(Test.isRunningTest()){
            batch=new List<Mark07_Archive__b>();List<String> keys=new List<String>(fake.keySet());keys.sort();
            for(String key:keys){
                Mark07_Archive__b a=fake.get(key);
                if(a.Person__c==ownerKey&&Date.valueOf(a.Day_Key__c)>=first&&Date.valueOf(a.Day_Key__c)<=last&&batch.size()<cap)batch.add(a);
            }
        }else{
            String cols='Person__c,Day_Key__c,Summary__c';
            if(mode!='index')cols+=',Scores__c';
            if(mode=='full')cols+=',Detail__c,Inputs__c,Experience__c,Tasks__c,Activity__c,Awards__c,Money__c';
            batch=Database.query('SELECT '+cols+' FROM Mark07_Archive__b WHERE Person__c=:ownerKey AND Day_Key__c>=:lo AND Day_Key__c<=:hi LIMIT :cap');
        }
        for(Mark07_Archive__b a:batch)result.add(decode(a,mode));
        return result;
    }
    public static List<Mark07_History__c> mergeDays(List<Mark07_History__c> live,Id pid,Date first,Date last,Integer cap,String mode){
        Map<Date,Mark07_History__c> days=new Map<Date,Mark07_History__c>();
        for(Mark07_History__c h:read(pid,first,last,cap,mode))days.put(h.Record_Date__c,h);
        for(Mark07_History__c h:live)days.put(h.Record_Date__c,h);
        List<Date> keys=new List<Date>(days.keySet());keys.sort();
        List<Mark07_History__c> result=new List<Mark07_History__c>();
        for(Date d:keys){if(result.size()==cap)break;result.add(days.get(d));}
        return result;
    }
    public static Boolean matches(Mark07_History__c h,Mark07_History__c archived){
        for(String key:FIELDS.split(',')){
            if(key=='Id')continue;
            Object v=h.get(key),w=archived.get(key);
            if(v instanceof String){if(!((String)v).equals((String)w))return false;}
            else if(v!=w)return false;
        }
        return true;
    }
}