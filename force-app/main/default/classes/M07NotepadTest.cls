@IsTest
private class M07NotepadTest {
    @TestSetup static void seed(){
        insert new Mark07_Profile__c(Name='Notes',Display_Name__c='Notes',External_Key__c='notepad-test',
            Active__c=true,User__c=UserInfo.getUserId(),User_Key__c=String.valueOf(UserInfo.getUserId()),
            Journey_Start_Date__c=Date.today().addDays(-1),V2_Start_Date__c=Date.today().addDays(-1));
    }
    private static Map<String,Object> callNote(String verb,String path,String rev,Object payload,Integer expected){
        RestRequest req=new RestRequest();
        RestContext.request=req;
        RestContext.response=new RestResponse();
        req.requestURI='/services/apexrest/mark07/v1/notepad/'+path;
        req.httpMethod=verb;
        if(rev!=null)req.addParameter('revision',rev);
        if(payload!=null)req.requestBody=Blob.valueOf(JSON.serialize(payload));
        if(verb=='POST')M07NotepadApi.handlePost();
        else if(verb=='PATCH')M07NotepadApi.handlePatch();
        else if(verb=='DELETE')M07NotepadApi.handleDelete();
        else M07NotepadApi.handleGet();
        String response=RestContext.response.responseBody.toString();
        System.assertEquals(expected,RestContext.response.statusCode,response.left(150));
        return (Map<String,Object>)((Map<String,Object>)JSON.deserializeUntyped(response)).get('data');
    }
    @IsTest static void roundTrip(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        Map<String,String> data=new Map<String,String>{'title'=>'Movies','text'=>'**Cinema**'};
        String k=(String)callNote('POST','',null,data,200).get('key');
        M07NoteSync worker=new M07NoteSync(pid,null);
        worker.execute(null);
        System.assertEquals(1,M07Storage.archiveStatus().get('noteCopies'));
        System.assertEquals(0,M07Storage.syncNotes());
        System.assertEquals('**Cinema**',callNote('GET',k,null,null,200).get('text'));
        Map<String,String> args=new Map<String,String>{'q'=>'cinema'};
        System.assertEquals(1,((List<Object>)callNote('POST','search',null,args,200).get('items')).size());
        args.put('cursor','b');
        System.assertEquals(0,((List<Object>)callNote('POST','search',null,args,200).get('items')).size());
        delete [SELECT Id FROM Mark07_Note__c];
        System.assertEquals('Archive',callNote('GET',k,null,null,200).get('source'));
        System.assertEquals(1,((List<Object>)callNote('POST','search',null,args,200).get('items')).size());
        data.put('text','Updated');
        callNote('PATCH',k,'1',data,200);
        callNote('PATCH',k,'1',data,409);
        worker.execute(null);
        System.assertEquals('Updated',M07NoteSync.read(pid,k,null,1)[0].Body__c);
        callNote('DELETE',k,'1',null,409);
        callNote('DELETE',k,'2',null,200);
        callNote('GET',k,null,null,400);
        worker.execute(null);
        System.assertEquals(0,M07NoteSync.countCopies(pid));
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Note__c]);
    }
    @IsTest static void titleSearch(){
        M07Storage.allowForTest=true;
        callNote('POST','',null,new Map<String,String>{'title'=>'Journal','text'=>'secretword'},200);
        Map<String,Object> args=new Map<String,Object>{'q'=>'secretword','titleOnly'=>true};
        System.assertEquals(0,((List<Object>)callNote('POST','search',null,args,200).get('items')).size());
        args.put('q','Journal');
        System.assertEquals(1,((List<Object>)callNote('POST','search',null,args,200).get('items')).size());
    }
    @IsTest static void boundaries(){
        M07Storage.allowForTest=true;
        Map<String,String> data=new Map<String,String>{'title'=>' ','text'=>'abc'};
        callNote('POST','',null,data,400);
        data.put('title','Notebook');
        data.put('Profile__c','other');
        callNote('POST','',null,data,400);
        callNote('GET','wrong',null,null,400);
        callNote('POST','search',null,new Map<String,String>{'cursor'=>'b-invalid'},400);
        data.remove('Profile__c');
        data.put('text','a'.repeat(131073));
        callNote('POST','',null,data,400);
        data.put('text','a'.repeat(131072));
        Test.startTest();
        callNote('POST','',null,data,200);
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Note__c WHERE Pending__c=false]);
    }
    @IsTest static void paginationAndIsolation(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        Mark07_Profile__c other=new Mark07_Profile__c(Name='Other',Display_Name__c='Other',User_Key__c='other-notes',External_Key__c='other-notes',Active__c=false,
            Journey_Start_Date__c=Date.today(),V2_Start_Date__c=Date.today());
        insert other;
        List<Mark07_Note__c> records=new List<Mark07_Note__c>();
        for(Integer i=0;i<7;i++){
            records.add(new Mark07_Note__c(Name='Title '+i,Body__c='Body',Profile__c=i==6?other.Id:pid,
                Note_Key__c='0'.repeat(31)+String.valueOf(i),Revision__c=1));
        }
        insert records;
        Map<String,String> args=new Map<String,String>();
        Map<String,Object> pageOne=callNote('POST','search',null,args,200);
        System.assertEquals(5,((List<Object>)pageOne.get('items')).size());
        args.put('cursor',(String)pageOne.get('cursor'));
        Map<String,Object> pageTwo=callNote('POST','search',null,args,200);
        System.assertEquals(1,((List<Object>)pageTwo.get('items')).size());
        callNote('GET',records[6].Note_Key__c,null,null,400);
        callNote('DELETE',records[6].Note_Key__c,'1',null,400);
        System.assertEquals(7,[SELECT COUNT() FROM Mark07_Note__c]);
    }
}