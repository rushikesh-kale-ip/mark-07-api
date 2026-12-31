@RestResource(urlMapping='/mark07/v1/notepad/*')
global with sharing class M07NotepadApi {
    @HttpGet global static void handleGet(){run('GET');}
    @HttpPost global static void handlePost(){run('POST');}
    @HttpPatch global static void handlePatch(){run('PATCH');}
    @HttpDelete global static void handleDelete(){run('DELETE');}
    private class ConflictException extends Exception {}
    private static void run(String verb){
        RestContext.response.addHeader('Cache-Control','no-store');
        try{
            String path=RestContext.request.requestURI.substringAfter('/notepad/');
            Boolean listing=verb=='POST' && path=='search';
            Boolean createNote=verb=='POST' && (path==''||path=='restore');
            M07Api.require(listing || createNote || (verb!='POST' && validKey(path)),'Invalid note path');
            Id pid=M07Api.profile(!listing && verb!='GET').Id;
            Object result;
            if(listing)result=search(pid,body());
            else if(verb=='GET')result=noteView(findNote(pid,path),true);
            else result=writeNote(pid,verb,path);
            M07Api.send(200,new Map<String,Object>{'ok'=>true,'data'=>result});
        }catch(ConflictException e){fail(409,'This note changed. Reopen it before saving.');}
        catch(M07Api.ApiException e){fail(400,e.getMessage());}
        catch(System.JSONException e){fail(400,'Invalid note JSON');}
        catch(Exception e){fail(500,'Notepad unavailable. Check permissions and archive status.');}
    }
    private static void fail(Integer code,String msg){
        M07Api.send(code,new Map<String,Object>{'ok'=>false,'error'=>msg});
    }
    private static Boolean validKey(String k){return k!=null && Pattern.matches('[0-9a-f]{32}',k);}
    private static Map<String,Object> body(){
        Blob b=RestContext.request.requestBody;
        M07Api.require(b!=null && b.size()<=810000,'Invalid note size');
        Object parsed=JSON.deserializeUntyped(b.toString());
        M07Api.require(parsed instanceof Map<String,Object>,'Expected note object');
        return (Map<String,Object>)parsed;
    }
    private static Mark07_Note__c fromCopy(Id pid,Mark07_NoteArchive__b a){
        return new Mark07_Note__c(Profile__c=pid,Name=a.Title__c,Body__c=a.Body__c,Note_Key__c=a.Note_Key__c,Revision__c=a.Revision__c);
    }
    private static Mark07_Note__c findNote(Id pid,String k){
        List<Mark07_Note__c> rows=[SELECT Id,Name,Note_Key__c,Revision__c,Body__c,Removing__c,Pending__c FROM Mark07_Note__c
            WHERE Profile__c=:pid AND Note_Key__c=:k LIMIT 1];
        if(!rows.isEmpty()){
            M07Api.require(!rows[0].Removing__c,'Note removed');
            return rows[0];
        }
        List<Mark07_NoteArchive__b> copies=M07NoteSync.read(pid,k,null,1);
        M07Api.require(!copies.isEmpty(),'Note not found');
        return fromCopy(pid,copies[0]);
    }
    private static Map<String,Object> noteView(Mark07_Note__c n,Boolean full){
        Map<String,Object> item=new Map<String,Object>{'key'=>n.Note_Key__c,'title'=>n.Name,'revision'=>n.Revision__c,
            'source'=>n.Id==null?'Archive':'Live','pending'=>n.Pending__c==true};
        if(full)item.put('text',n.Body__c==null?'':n.Body__c);
        return item;
    }
    private static Object writeNote(Id pid,String verb,String path){
        Boolean removing=verb=='DELETE';
        Mark07_Note__c n;
        if(verb=='POST'){
            String k=String.valueOf(9999999999999L-System.now().getTime())+EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(19);
            if(path=='restore'){
                k=M07Api.param('key');
                M07Api.require(validKey(k) && M07Api.profile(false).External_Key__c==M07Api.param('owner') &&
                    FeatureManagement.checkPermission('M07_Restore_V2'),'Check note owner and restore permission');
                if([SELECT COUNT() FROM Mark07_Note__c WHERE Profile__c=:pid AND Note_Key__c=:k]>0 ||
                    !M07NoteSync.read(pid,k,null,1).isEmpty())return 'skipped';
            }
            n=new Mark07_Note__c(Profile__c=pid,Note_Key__c=k,Revision__c=0);
        }else{
            n=findNote(pid,path);
            if(M07Api.param('revision')!=String.valueOf(n.Revision__c.intValue()))throw new ConflictException();
        }
        if(!removing){
            Map<String,Object> data=body();
            M07Api.require(data.size()==2 && data.get('title') instanceof String && data.get('text') instanceof String,'Expected title and text');
            String title=((String)data.get('title')).trim(), content=(String)data.get('text');
            M07Api.require(!String.isBlank(title) && title.length()<=80 && content.length()<=131072,'Check note title and content length');
            n.Name=title; n.Body__c=content;
        }
        n.Pending__c=true; n.Removing__c=removing; n.Revision__c++;
        Savepoint sp=Database.setSavepoint();
        try{
            upsert n;
            System.enqueueJob(new M07NoteSync(pid,n.Id));
            return noteView(n,false);
        }catch(Exception e){
            Database.rollback(sp);
            throw e;
        }
    }
    private static Boolean matches(Mark07_Note__c n,String q,Boolean titleOnly){
        return String.isBlank(q) || n.Name.containsIgnoreCase(q) || (!titleOnly && n.Body__c!=null && n.Body__c.containsIgnoreCase(q));
    }
    // Bounded pages keep the long text out of list responses and the search term out of URLs.
    private static Object search(Id pid,Map<String,Object> args){
        String q=M07Api.str(args.get('q')), cursorKey=M07Api.str(args.get('cursor'));
        M07Api.require(q==null || q.length()<=128,'Search is limited to 128 characters');
        Boolean titleOnly=args.get('titleOnly')==true;
        Boolean archived=cursorKey!=null && cursorKey.startsWith('b');
        String k=String.isEmpty(cursorKey)?null:cursorKey.substring(1);
        M07Api.require(cursorKey==null || (archived && (k=='' || validKey(k))) || (cursorKey.startsWith('l') && validKey(k)),'Invalid cursor');
        List<Object> items=new List<Object>();
        String nextKey;
        if(!archived){
            Datetime stamp;
            Id lastId;
            String soql='SELECT Id,Name,Note_Key__c,Revision__c,Body__c,Pending__c FROM Mark07_Note__c WHERE Profile__c=:pid AND Removing__c=false';
            if(k!=null){
                List<Mark07_Note__c> anchor=[SELECT Id,LastModifiedDate FROM Mark07_Note__c WHERE Profile__c=:pid AND Note_Key__c=:k];
                M07Api.require(!anchor.isEmpty(),'Refresh the list to continue');
                lastId=anchor[0].Id; stamp=anchor[0].LastModifiedDate;
                soql+=' AND (LastModifiedDate<:stamp OR (LastModifiedDate=:stamp AND Id<:lastId))';
            }
            List<Mark07_Note__c> live=Database.query(soql+' ORDER BY LastModifiedDate DESC, Id DESC LIMIT 5');
            for(Mark07_Note__c n:live)if(matches(n,q,titleOnly))items.add(noteView(n,false));
            nextKey=live.size()==5?'l'+live[4].Note_Key__c:'b';
        }else{
            List<String> orderedKeys=M07NoteSync.archiveKeys(pid,k==''?null:k);
            Set<String> keys=new Set<String>(orderedKeys);
            List<Mark07_Note__c> mirrors=[SELECT Note_Key__c FROM Mark07_Note__c WHERE Profile__c=:pid AND Note_Key__c IN :keys];
            for(Mark07_Note__c n:mirrors)keys.remove(n.Note_Key__c);
            Integer scanned=0;
            for(String archiveKey:orderedKeys){
                nextKey='b'+archiveKey;
                if(!keys.contains(archiveKey))continue;
                List<Mark07_NoteArchive__b> copies=M07NoteSync.read(pid,archiveKey,null,1);
                if(!copies.isEmpty()){
                    Mark07_Note__c n=fromCopy(pid,copies[0]);
                    if(matches(n,q,titleOnly))items.add(noteView(n,false));
                }
                scanned++;
                if(scanned==5)break;
            }
            if(scanned<5 && orderedKeys.size()<250)nextKey=null;
        }
        return new Map<String,Object>{'items'=>items,'cursor'=>nextKey};
    }
}