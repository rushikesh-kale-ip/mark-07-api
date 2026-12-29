// Compact calculation-only index. Full records remain in the Big Object.
// Access only through the locked, authenticated Profile. No archive SOQL in load().
public with sharing class M07ArchiveIndex {
    private static final List<String> BADGES=new List<String>{'discipline','selfControl','willpower','intelligence','execution','comfortZone'};
    private static final Integer CAPACITY=10000;
    private static final Integer BADGE_LOOKBACK=70;
    private static final String ENTRY='index.json';
    private Map<Date,List<Object>> entries=new Map<Date,List<Object>>();

    public static M07ArchiveIndex load(Mark07_Profile__c p){
        Id pid=p.Id;
        String stored=[SELECT Archive_Index_JSON__c FROM Mark07_Profile__c WHERE Id=:pid].Archive_Index_JSON__c;
        M07ArchiveIndex result=new M07ArchiveIndex();
        if(String.isBlank(stored)){
            // For an existing archive-age profile, do not silently assume all archived days are absent.
            M07Api.require(p.V2_Start_Date__c==null||p.V2_Start_Date__c>Date.today().addDays(-30),
                'Initialize the archive calculation index in Storage Management before saving.');
            result.write(p);
            return result;
        }
        String payload=stored;
        if(stored.startsWith('zip:')){
            Compression.ZipReader reader=new Compression.ZipReader(EncodingUtil.base64Decode(stored.substring(4)));
            payload=reader.extract(reader.getEntry(ENTRY)).toString();
        }
        List<Object> rows=(List<Object>)JSON.deserializeUntyped(payload);
        M07Api.require(rows.size()<=CAPACITY,'Archive index capacity exceeded');
        for(Object raw:rows){
            List<Object> row=(List<Object>)raw;
            M07Api.require(row.size()==7+BADGES.size(),'Invalid archive calculation index');
            Date d=Date.valueOf((String)row[0]);
            M07Api.require(!result.entries.containsKey(d),'Duplicate archive calculation date');
            result.entries.put(d,row);
        }
        return result;
    }
    private void remember(Mark07_History__c h,Boolean withScores){
        List<Object> row=new List<Object>{String.valueOf(h.Record_Date__c),h.Daily_XP__c,h.Saved_Amount__c,
            h.Daily_Strain__c,h.Finalized__c==true,h.Work_Logged__c==true,h.Work_Excluded__c==true};
        Map<String,Object> scores=new Map<String,Object>();
        if(withScores&&!String.isBlank(h.Scores_JSON__c)){
            Map<String,Object> result=M07V2Inputs.objectMap(JSON.deserializeUntyped(h.Scores_JSON__c));
            scores=M07V2Inputs.objectMap(result.get('scores'));
        }
        for(String key:BADGES)row.add(scores.get(key));
        entries.put(h.Record_Date__c,row);
    }
    private void write(Mark07_Profile__c p){
        M07Api.require(entries.size()<=CAPACITY,'Archive index capacity exceeded; History retained');
        List<Date> days=new List<Date>(entries.keySet());days.sort();
        List<Object> rows=new List<Object>();
        for(Date d:days){
            List<Object> row=entries.get(d);
            // Old badge scores can't contribute to any editable date's rolling window.
            if(d<Date.today().addDays(-BADGE_LOOKBACK))
                for(Integer i=7;i<row.size();i++)row[i]=null;
            rows.add(row);
        }
        String payload=JSON.serialize(rows);
        if(payload.length()>120000){
            Compression.ZipWriter writer=new Compression.ZipWriter();
            writer.addEntry(ENTRY,Blob.valueOf(payload));
            payload='zip:'+EncodingUtil.base64Encode(writer.getArchive());
        }
        M07Api.require(payload.length()<=131072,'Archive index field capacity exceeded; History retained');
        update new Mark07_Profile__c(Id=p.Id,Archive_Index_JSON__c=payload);
    }
    // Existing archived-only dates can be indexed once by the storage operator.
    // This is NOT a Daily/API write path. All archive queries precede Profile DML.
    public static Integer rebuild(Mark07_Profile__c p){
        M07Api.require(!Trigger.isExecuting,'Archive index rebuild must run outside triggers');
        M07ArchiveIndex indexData=new M07ArchiveIndex();
        if(p.V2_Start_Date__c!=null){
            Date cutoff=Date.today().addDays(-30);
            List<Mark07_History__c> summaries=M07Archive.read(p.Id,p.V2_Start_Date__c,cutoff,CAPACITY+1,'index');
            M07Api.require(summaries.size()<=CAPACITY,'Archive index capacity exceeded');
            for(Mark07_History__c h:summaries)indexData.remember(h,false);
            Date first=Date.today().addDays(-BADGE_LOOKBACK);
            if(first<p.V2_Start_Date__c)first=p.V2_Start_Date__c;
            for(Mark07_History__c h:M07Archive.read(p.Id,first,cutoff,100,'scores'))indexData.remember(h,true);
        }
        indexData.write(p);
        return indexData.entries.size();
    }
    // Called only after the storage service has verified all full archive snapshots.
    // Updating the index and deleting History are one normal-DML transaction.
    public static void rememberVerified(Mark07_Profile__c p,List<Mark07_History__c> verified){
        if(verified.isEmpty())return;
        M07ArchiveIndex indexData=load(p);
        for(Mark07_History__c h:verified){
            M07Api.require(h.Profile__c==p.Id && h.Record_Date__c<=Date.today().addDays(-30),'Invalid archive index row');
            indexData.remember(h,true);
        }
        indexData.write(p);
    }
    public List<Mark07_History__c> mergeLive(List<Mark07_History__c> live){
        Map<Date,Mark07_History__c> merged=new Map<Date,Mark07_History__c>();
        for(Date d:entries.keySet()){
            List<Object> row=entries.get(d);
            merged.put(d,new Mark07_History__c(Record_Date__c=d,Daily_XP__c=M07V2Inputs.readNumber(row[1]),
                Saved_Amount__c=M07V2Inputs.readNumber(row[2]),Daily_Strain__c=M07V2Inputs.readNumber(row[3]),
                Finalized__c=(Boolean)row[4],Work_Logged__c=(Boolean)row[5],Work_Excluded__c=(Boolean)row[6]));
        }
        Set<Date> seen=new Set<Date>();
        for(Mark07_History__c h:live){
            M07Api.require(seen.add(h.Record_Date__c),'Duplicate history date');
            merged.put(h.Record_Date__c,h);
        }
        M07Api.require(merged.size()<=CAPACITY,'History index capacity exceeded');
        List<Date> days=new List<Date>(merged.keySet());days.sort();
        List<Mark07_History__c> result=new List<Mark07_History__c>();
        for(Date d:days)result.add(merged.get(d));
        return result;
    }
    public Map<Date,M07V2Engine.Result> badgeDays(Date first){
        Map<Date,M07V2Engine.Result> days=new Map<Date,M07V2Engine.Result>();
        for(Date d:entries.keySet()){
            if(d<first)continue;
            List<Object> row=entries.get(d);
            M07V2Engine.Result result=new M07V2Engine.Result();
            for(Integer i=0;i<BADGES.size();i++)result.scores.put(BADGES[i],M07V2Inputs.readNumber(row[7+i]));
            days.put(d,result);
        }
        return days;
    }
}
