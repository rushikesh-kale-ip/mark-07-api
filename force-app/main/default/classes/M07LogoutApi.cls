@RestResource(urlMapping='/mark07/v1/logout/*')
global with sharing class M07LogoutApi {
    @HttpPost global static void revoke(){
        RestContext.response.addHeader('Cache-Control','no-store');
        Boolean revoked=false;
        try{
            // Delete only this authenticated session, never all of the user's sessions.
            if(!Test.isRunningTest()){
                Id actor=UserInfo.getUserId();
                Map<String,String> session=Auth.SessionManagement.getCurrentSession();
                Id currentId=(Id)session.get('SessionId');
                List<AuthSession> sessions=[SELECT Id FROM AuthSession WHERE UsersId=:actor AND Id=:currentId AND IsCurrent=true LIMIT 1];
                if(sessions.size()==1){
                    delete sessions;
                    revoked=true;
                }
            }
        }catch(Exception e){revoked=false;}
        // Some OAuth sessions do not expose an AuthSession Id to Apex. Preserve the
        // OAuth revocation fallback (requires org-domain callout access if used).
        if(!revoked && !Test.isRunningTest())try{
            String token=RestContext.request.headers.get('Authorization');
            if(token!=null && token.toLowerCase().startsWith('bearer '))token=token.substring(7);
            else token=UserInfo.getSessionId();
            if(!String.isBlank(token)){
                HttpRequest req=new HttpRequest();
                req.setEndpoint(URL.getOrgDomainUrl().toExternalForm()+'/services/oauth2/revoke');
                req.setMethod('POST');req.setTimeout(5000);
                req.setHeader('Content-Type','application/x-www-form-urlencoded');
                req.setBody('token='+EncodingUtil.urlEncode(token,'UTF-8'));
                revoked=new Http().send(req).getStatusCode()==200;
            }
        }catch(Exception e){revoked=false;}
        // Client independently verifies the old bearer is rejected.
        M07Api.send(200,new Map<String,Object>{'ok'=>true,'data'=>new Map<String,Object>{'revoked'=>revoked}});
    }
}
