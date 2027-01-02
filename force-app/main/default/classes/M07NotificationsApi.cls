@RestResource(urlMapping='/mark07/v1/notifications/*')
global with sharing class M07NotificationsApi {
    private static String suffix(){
        String uri=RestContext.request.requestURI;
        return uri.contains('/notifications/')?uri.substringAfter('/notifications/'):'';
    }
    private static void result(Object data){M07Api.send(200,new Map<String,Object>{'ok'=>true,'data'=>data});}
    private static void error(String message){M07Api.send(400,new Map<String,Object>{'ok'=>false,'error'=>message});}
    private static void headers(){RestContext.response.addHeader('Cache-Control','private, no-store');RestContext.response.addHeader('Content-Type','application/json');}
    @HttpGet global static void status(){
        headers();
        try{
            String path=suffix();
            if(path=='inbox'){
                // The inbox needs the linked profile ID, never the push token.
                Id pid=M07Api.profile(false).Id;
                Integer pageLimit=200;
                List<Mark07_Action__c> rows=[SELECT Id,Name,Due_Date__c,CreatedDate,Details__c
                    FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Notification'
                    WITH USER_MODE ORDER BY CreatedDate DESC,Id DESC LIMIT :pageLimit];
                Integer total=rows.size();
                if(total==pageLimit){
                    total=[SELECT COUNT() FROM Mark07_Action__c
                        WHERE Profile__c=:pid AND Type__c='Notification' WITH USER_MODE];
                }
                result(new Map<String,Object>{'items'=>rows,'count'=>total});
            }else if(path=='')retired();
            else error('Unknown notification endpoint');
        }catch(Exception e){error('Unable to load notifications');}
    }
    private static void retired(){M07Api.send(410,new Map<String,Object>{'ok'=>false,'error'=>'External notifications retired. Use the in-app inbox.'});}
    @HttpPut global static void save(){headers();retired();}
    @HttpDelete global static void disable(){
        headers();
        try{
            Id pid=M07Api.profile(false).Id;String path=suffix();
            if(path==''){retired();return;}
            List<Mark07_Action__c> rows;
            if(path=='inbox')rows=[SELECT Id FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Notification' WITH USER_MODE LIMIT 10000];
            else if(path.startsWith('inbox/')){
                Id noticeId=(Id)path.substringAfter('inbox/');
                rows=[SELECT Id FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Notification' AND Id=:noticeId WITH USER_MODE];
            }else{error('Unknown notification endpoint');return;}
            if(!rows.isEmpty())delete as user rows;
            result(new Map<String,Object>{'deleted'=>rows.size()});
        }catch(Exception e){error('Unable to update notifications');}
    }
    @HttpPost global static void testPush(){headers();retired();}
}
