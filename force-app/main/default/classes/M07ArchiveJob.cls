public with sharing class M07ArchiveJob implements Queueable {
    private Date afterDate;
    public M07ArchiveJob(Date cursorDate){afterDate=cursorDate;}
    public void execute(QueueableContext ctx){
        Mark07_Profile__c p=M07Api.profile(false);
        Id pid=p.Id;Date cutoff=Date.today().addDays(-30);
        Date cursorDate=afterDate==null?Date.newInstance(1900,1,1):afterDate;
        List<Mark07_History__c> days=Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c>:cursorDate AND Record_Date__c<=:cutoff ORDER BY Record_Date__c LIMIT 5');
        List<Mark07_Archive__b> batch=new List<Mark07_Archive__b>();
        for(Mark07_History__c h:days)batch.add(M07Archive.encode(h));
        M07Archive.store(batch);
        if(days.size()==5)System.enqueueJob(new M07ArchiveJob(days[4].Record_Date__c));
    }
}
