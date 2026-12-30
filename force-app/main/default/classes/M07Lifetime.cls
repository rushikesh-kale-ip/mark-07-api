public with sharing class M07Lifetime {
    public class Entry {
        public String vName;
        public String vExternalKey;
        public String vScope;
        public String vSubjectKey;
        public Decimal vTotalXP;
        public Decimal vLevel;
        public Decimal vPracticeMinutes;
        public String vMastery;
        public Date vLastPracticed;
        public String vRuleKey;
        public Decimal vRewardXP;
        public Datetime vUnlockedAt;
        public String vEvidenceJSON;
        public Map<String,Object> asMap(){
            return new Map<String,Object>{'Name'=>vName,
                'External_Key__c'=>vExternalKey,
                'Scope__c'=>vScope,
                'Subject_Key__c'=>vSubjectKey,
                'Total_XP__c'=>vTotalXP,
                'Level__c'=>vLevel,
                'Practice_Minutes__c'=>vPracticeMinutes,
                'Mastery__c'=>vMastery,
                'Last_Practiced__c'=>vLastPracticed,
                'Rule_Key__c'=>vRuleKey,
                'Reward_XP__c'=>vRewardXP,
                'Unlocked_At__c'=>vUnlockedAt,
                'Evidence_JSON__c'=>vEvidenceJSON};
        }
    }
    public static Entry fromFields(Map<String,Object> data){
        Entry e=new Entry();
        e.vName=(String)data.get('Name');
        e.vExternalKey=(String)data.get('External_Key__c');
        e.vScope=(String)data.get('Scope__c');
        e.vSubjectKey=(String)data.get('Subject_Key__c');
        e.vTotalXP=data.get('Total_XP__c')==null?null:Decimal.valueOf(String.valueOf(data.get('Total_XP__c')));
        e.vLevel=data.get('Level__c')==null?null:Decimal.valueOf(String.valueOf(data.get('Level__c')));
        e.vPracticeMinutes=data.get('Practice_Minutes__c')==null?null:Decimal.valueOf(String.valueOf(data.get('Practice_Minutes__c')));
        e.vMastery=(String)data.get('Mastery__c');
        e.vLastPracticed=(Date)data.get('Last_Practiced__c');
        e.vRuleKey=(String)data.get('Rule_Key__c');
        e.vRewardXP=data.get('Reward_XP__c')==null?null:Decimal.valueOf(String.valueOf(data.get('Reward_XP__c')));
        e.vUnlockedAt=(Datetime)data.get('Unlocked_At__c');
        e.vEvidenceJSON=(String)data.get('Evidence_JSON__c');
        return e;
    }
    private static List<Entry> load(Id pid,Boolean mastery){
        // Read only the requested long text. A write later in this transaction must be visible.
        String raw;
        if(mastery)raw=[SELECT Mastery_JSON__c FROM Mark07_Profile__c WHERE Id=:pid].Mastery_JSON__c;
        else raw=[SELECT Awards_JSON__c FROM Mark07_Profile__c WHERE Id=:pid].Awards_JSON__c;
        return String.isBlank(raw)?new List<Entry>():(List<Entry>)JSON.deserialize(raw,List<Entry>.class);
    }
    public static List<Entry> progress(Id pid){return load(pid,true);}
    public static List<Entry> awards(Id pid){return load(pid,false);}
    public static void mergeProgress(Id pid,List<Entry> rows){
        if(rows.isEmpty())return;
        Map<String,Entry> allRows=new Map<String,Entry>();
        for(Entry e:progress(pid))allRows.put(e.vScope+'|'+e.vSubjectKey,e);
        for(Entry e:rows)allRows.put(e.vScope+'|'+e.vSubjectKey,e);
        update new Mark07_Profile__c(Id=pid,Mastery_JSON__c=JSON.serialize(allRows.values(),true));
    }
    public static void mergeAwards(Id pid,List<Entry> rows){
        if(rows.isEmpty())return;
        List<Entry> allRows=awards(pid);
        Set<String> earned=new Set<String>();
        for(Entry e:allRows)earned.add(e.vRuleKey);
        for(Entry e:rows){
            if(earned.add(e.vRuleKey)){
                if(allRows.isEmpty())
                    allRows.add(e);
                else
                    allRows.add(0,e);
            }
        }
        update new Mark07_Profile__c(Id=pid,Awards_JSON__c=JSON.serialize(allRows,true));
    }
    public static Object page(Id pid,String module,String afterKey,Integer pageSize){
        List<Entry> source=load(pid,module=='progress');
        Map<String,Entry> indexed=new Map<String,Entry>();
        for(Entry e:source)if(afterKey==null||e.vExternalKey.compareTo(afterKey)>0)indexed.put(e.vExternalKey,e);
        List<String> keys=new List<String>(indexed.keySet());keys.sort();
        List<Object> items=new List<Object>();String last;
        List<String> fields=M07Catalog.FIELDS.get(module).split(',');
        for(String k:keys){
            if(items.size()==pageSize)break;
            Entry e=indexed.get(k);Map<String,Object> raw=e.asMap();
            Map<String,Object> out=new Map<String,Object>{'key'=>k,'name'=>e.vName};
            for(String f:fields)out.put(f,raw.get(f));
            items.add(out);last=k;
        }
        return new Map<String,Object>{'items'=>items,'nextCursor'=>keys.size()>pageSize?last:null};
    }
}
