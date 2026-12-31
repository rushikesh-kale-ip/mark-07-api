@RestResource(urlMapping='/mark07/v1/notifications/*')
global with sharing class M07NotificationsApi {
    private static Mark07_Profile__c linked(){
        Id pid=M07Api.profile(false).Id;
        return [SELECT Id,Push_Token__c FROM Mark07_Profile__c WHERE Id=:pid LIMIT 1];
    }
    private static String suffix(){
        String uri=RestContext.request.requestURI;
        return uri.contains('/notifications/')?uri.substringAfter('/notifications/'):'';
    }
    private static Object device(Mark07_Profile__c p){
        String hash=String.isBlank(p.Push_Token__c)?null:EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(p.Push_Token__c)));
        return new Map<String,Object>{'enabled'=>hash!=null,'fingerprint'=>hash};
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
            }else if(path=='')result(device(linked()));
            else error('Unknown notification endpoint');
        }catch(Exception e){error('Unable to load notifications');}
    }
    @HttpPut global static void save(){
        headers();
        try{
            M07Api.require(suffix()=='','Unknown notification endpoint');
            Mark07_Profile__c p=linked();Map<String,Object> body=M07Api.body();
            String token=(String)body.get('token');
            M07Api.require(body.keySet()==new Set<String>{'token'} && !String.isBlank(token) && token.length()<=4096 && Pattern.matches('[A-Za-z0-9:_-]+',token),'Invalid token');
            if(p.Push_Token__c!=token){
                update new Mark07_Profile__c(Id=p.Id,Push_Token__c=token);
                p.Push_Token__c=token;
            }
            result(device(p));
        }catch(Exception e){error('Unable to register device');}
    }
    @HttpDelete global static void disable(){
        headers();
        try{
            Id pid=M07Api.profile(false).Id;String path=suffix();
            if(path==''){
                Mark07_Profile__c change=new Mark07_Profile__c(Id=pid,Push_Token__c=null);
                update change;
                result(device(change));return;
            }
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
    @HttpPost global static void testPush(){
        headers();
        try{
            if(suffix()=='telegram'){
                if(!M07Notify.telegram('MARK 07 · Telegram test')){error('Telegram unavailable. Check owner and credentials.');return;}
                result(new Map<String,Object>{'accepted'=>true});return;
            }
            M07Api.require(suffix()=='','Unknown notification endpoint');
            Mark07_Profile__c p=linked();
            String status=M07Notify.pushStatus(p.Push_Token__c,'MARK 07','Notifications are connected.','/notification-settings','m07-test-'+System.now().getTime());
            if(status!='ACCEPTED'){error(status);return;}
            result(new Map<String,Object>{'accepted'=>true});
        }catch(Exception e){error('Unable to send test notification');}
    }
}