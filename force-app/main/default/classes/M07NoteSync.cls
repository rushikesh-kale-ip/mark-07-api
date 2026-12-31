// Only this service touches the note Big Object. Each key has one current copy.
public with sharing class M07NoteSync implements Queueable {
    private Id profileId;
    private Id targetId;
    public M07NoteSync(Id pid, Id noteId){ profileId=pid; targetId=noteId; }
    @TestVisible private static Map<String,Mark07_NoteArchive__b> fake=new Map<String,Mark07_NoteArchive__b>();
    public static List<Mark07_NoteArchive__b> read(Id pid,String exactKey,String afterKey,Integer cap){
        String person=String.valueOf(pid);
        if(Test.isRunningTest()){
            List<Mark07_NoteArchive__b> result=new List<Mark07_NoteArchive__b>();
            List<String> keys=new List<String>(fake.keySet());
            keys.sort();
            for(String k:keys){
                Mark07_NoteArchive__b a=fake.get(k);
                if(a.Person__c==person && (exactKey==null || exactKey==a.Note_Key__c) &&
                   (afterKey==null || a.Note_Key__c.compareTo(afterKey)>0) && result.size()<cap)result.add(a);
            }
            return result;
        }
        String soql='SELECT Person__c,Note_Key__c,Title__c,Body__c,Revision__c FROM Mark07_NoteArchive__b WHERE Person__c=:person';
        if(exactKey!=null)soql+=' AND Note_Key__c=:exactKey';
        else if(afterKey!=null)soql+=' AND Note_Key__c>:afterKey';
        return Database.query(soql+' LIMIT :cap');
    }
    // Scan index keys first. A page of 250 mirrored notes needs no archived text reads.
    public static List<String> archiveKeys(Id pid,String afterKey){
        List<String> keys=new List<String>();
        if(Test.isRunningTest()){
            for(Mark07_NoteArchive__b a:read(pid,null,afterKey,250))keys.add(a.Note_Key__c);
        }else{
            String person=String.valueOf(pid);
            String soql='SELECT Note_Key__c FROM Mark07_NoteArchive__b WHERE Person__c=:person';
            if(afterKey!=null)soql+=' AND Note_Key__c>:afterKey';
            List<Mark07_NoteArchive__b> pageRows=Database.query(soql+' LIMIT 250');
            for(Mark07_NoteArchive__b a:pageRows)keys.add(a.Note_Key__c);
        }
        keys.sort();
        return keys;
    }
    public static Integer countCopies(Id pid){
        String person=String.valueOf(pid);
        if(Test.isRunningTest())return read(pid,null,null,10001).size();
        List<Mark07_NoteArchive__b> keys=Database.query('SELECT Note_Key__c FROM Mark07_NoteArchive__b WHERE Person__c=:person LIMIT 10001');
        return keys.size();
    }
    public void execute(QueueableContext ctx){
        Id pid=profileId;
        // Re-read under lock. A queued job never carries a stale body or a token.
        List<Mark07_Note__c> rows;
        if(targetId==null)rows=[SELECT Id,Name,Note_Key__c,Body__c,Revision__c,Removing__c FROM Mark07_Note__c
            WHERE Profile__c=:pid AND Pending__c=true LIMIT 4 FOR UPDATE];
        else rows=[SELECT Id,Name,Note_Key__c,Body__c,Revision__c,Removing__c FROM Mark07_Note__c
            WHERE Profile__c=:pid AND Pending__c=true AND Id=:targetId FOR UPDATE];
        if(rows.isEmpty())return;
        Set<Id> ids=new Map<Id,Mark07_Note__c>(rows).keySet();
        if(!Test.isRunningTest())System.attachFinalizer(new CheckCopies(pid,ids,targetId==null && rows.size()==4));
        List<Mark07_NoteArchive__b> saves=new List<Mark07_NoteArchive__b>();
        List<Mark07_NoteArchive__b> removals=new List<Mark07_NoteArchive__b>();
        for(Mark07_Note__c n:rows){
            Mark07_NoteArchive__b a=new Mark07_NoteArchive__b(Person__c=String.valueOf(pid),Note_Key__c=n.Note_Key__c);
            String k=a.Person__c+a.Note_Key__c;
            if(n.Removing__c){
                if(Test.isRunningTest())fake.remove(k);
                else removals.add(a);
            }else{
                a.Title__c=n.Name; a.Body__c=n.Body__c; a.Revision__c=n.Revision__c;
                if(Test.isRunningTest())fake.put(k,a);
                else saves.add(a);
            }
        }
        if(!saves.isEmpty())for(Database.SaveResult r:Database.insertImmediate(saves))
            M07Api.require(r.isSuccess(),'Note copy failed');
        if(!removals.isEmpty())Database.deleteImmediate(removals);
        if(Test.isRunningTest())verifyCopies(pid,ids);
    }
    private class CheckCopies implements Finalizer {
        private Id pid;
        private Set<Id> ids;
        private Boolean more;
        CheckCopies(Id p,Set<Id> keys,Boolean another){pid=p;ids=keys;more=another;}
        public void execute(FinalizerContext ctx){
            if(ctx.getResult()!=System.ParentJobResult.SUCCESS)return;
            Integer done=M07NoteSync.verifyCopies(pid,ids);
            if(more && done==ids.size())System.enqueueJob(new M07NoteSync(pid,null));
        }
    }
    // Normal DML only in the separate finalizer transaction. Unverified work stays pending.
    private static Integer verifyCopies(Id pid,Set<Id> ids){
        List<Mark07_Note__c> verified=new List<Mark07_Note__c>(),removed=new List<Mark07_Note__c>();
        for(Mark07_Note__c n:[SELECT Id,Name,Note_Key__c,Body__c,Revision__c,Removing__c FROM Mark07_Note__c
                WHERE Profile__c=:pid AND Id IN :ids AND Pending__c=true FOR UPDATE]){
            List<Mark07_NoteArchive__b> copies=read(pid,n.Note_Key__c,null,1);
            if(n.Removing__c){
                if(copies.isEmpty())removed.add(n);
            }else if(!copies.isEmpty() && copies[0].Revision__c==n.Revision__c &&
                n.Name.equals(copies[0].Title__c) && (n.Body__c==null ? copies[0].Body__c==null : n.Body__c.equals(copies[0].Body__c))){
                verified.add(new Mark07_Note__c(Id=n.Id,Pending__c=false));
            }
        }
        if(!verified.isEmpty())update verified;
        if(!removed.isEmpty())delete removed;
        return verified.size()+removed.size();
    }
}
