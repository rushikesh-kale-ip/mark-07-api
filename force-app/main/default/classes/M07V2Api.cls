@RestResource(urlMapping='/mark07/v2/*')
global with sharing class M07V2Api {
    @HttpGet global static void handleGet(){run('GET');}
    @HttpPut global static void handlePut(){run('PUT');}
    @HttpPost global static void handlePost(){run('POST');}
    private static Date dateParam(String name,Date fallback){String valueText=M07Api.param(name);return String.isBlank(valueText)?fallback:M07Api.day(valueText);}
    private static void fail(Integer code,String reason){M07Api.send(code,new Map<String,Object>{'ok'=>false,'error'=>reason});}
    private static void run(String method){
        RestContext.response.addHeader('Content-Type','application/json; charset=UTF-8');
        RestContext.response.addHeader('Cache-Control','private, no-store');
        Savepoint sp;
        try {
            String uri=RestContext.request.requestURI.substringAfter('/mark07/v2/');
            Boolean generate=method=='POST' && uri=='studio' && M07Api.param('op')=='generate';
            if(method!='GET' && !generate)sp=Database.setSavepoint();
            Mark07_Profile__c p=M07Api.profile(method!='GET' && !generate);
            Date today=Date.today();
            Object data;
            if(uri=='studio')data=M07Studio.handle(p,method,M07Api.param('op'));
            else if(method=='PUT'&&uri=='daily')data=M07V2Store.save(p,M07V2Inputs.objectMap(M07Api.body()));
            else if(method=='PUT'&&uri=='profile')data=M07V2Store.settings(p,M07V2Inputs.objectMap(M07Api.body()));
            else if(method=='POST'&&uri.startsWith('tasks/')&&(uri.endsWith('/complete')||uri.endsWith('/delete'))){
                List<String> parts=uri.split('/');M07Api.require(parts.size()==3,'Invalid task path');
                String taskKey=EncodingUtil.urlDecode(parts[1],'UTF-8');
                data=parts[2]=='complete'?M07V2Store.completeTask(p,taskKey):M07V2Store.deleteTask(p,taskKey);
            }else if(method=='GET'){
                if(uri=='daily'||(uri=='history'&&!String.isBlank(M07Api.param('date')))){
                    Date dt=dateParam('date',today);M07Api.require(dt<=today,'Future date');
                    data=M07V2Store.readDay(p,dt);
                }else if(uri=='history'||uri=='calendar'||uri=='progress'||uri=='backup/history'||uri=='finance'){
                    Date defaultStart=uri=='backup/history'?p.Journey_Start_Date__c:today.addDays(-29);
                    Date fromDate=dateParam('from',defaultStart),toDate=dateParam('to',today);
                    M07Api.require(fromDate!=null&&fromDate<=toDate&&toDate<=today,'Invalid date range');
                    if(uri=='finance')data=M07V2Store.finance(p,fromDate,toDate);
                    else {
                        String sizeText=M07Api.param('limit');Integer pageSize=String.isBlank(sizeText)?5:Integer.valueOf(sizeText);
                        data=M07V2Store.page(p,fromDate,toDate,dateParam('cursor',null),pageSize,uri=='progress'?M07Api.param('metric'):null);
                    }
                }else if(uri=='dashboard'&&!String.isBlank(M07Api.param('days'))){
                    String period=M07Api.param('days');
                    M07Api.require(new Set<String>{'7','30','90'}.contains(period),'Invalid overview period');
                    data=M07V2Store.periodOverview(p,Integer.valueOf(period));
                }else if(uri=='dashboard'||uri=='rewards')data=M07V2Store.overview(p,uri=='rewards');
                else if(uri=='profile')data=M07V2Store.settingsView(p);
                else if(uri=='schema')data=new Map<String,Object>{'ruleId'=>M07V2Engine.VERSION,'fields'=>M07V2Inputs.dictionary(),'timeLog'=>new Map<String,Object>{'maxLength'=>8192,'blockMaxLength'=>1000,'startHours'=>new List<String>{'06','09','12','15','18','21','00','03'}}};
                else M07Api.require(false,'Unknown route');
            }else M07Api.require(false,'Unsupported route or method');
            if(sp!=null){Database.releaseSavepoint(sp);sp=null;}
            M07Api.send(200,new Map<String,Object>{'ok'=>true,'data'=>data});
         }catch(M07Coach.CoachException e){rollback(sp);if(e.getMessage().startsWith('M07_ACCESS'))fail(403,'Coach permission required');else fail(400,'AI review unavailable. Please retry later.');}
        catch(M07CoachFacts.FactsException e){rollback(sp);fail(400,'No finalized review scores for this date.');}
        catch(M07V2Store.ConflictException  e){rollback(sp);fail(409,e.getMessage());}
        catch(M07Api.ApiException e){rollback(sp);fail(400,e.getMessage());}
        catch(M07Engine.BadInputException e){rollback(sp);fail(409,e.getMessage());}
        catch(JSONException e){rollback(sp);fail(400,'Invalid JSON');}
        catch(TypeException e){rollback(sp);fail(400,'Invalid value type');}
        catch(QueryException e){rollback(sp);fail(403,'Read access or query conflict');}
        catch(DmlException e){rollback(sp);fail(409,'Write rejected; check permissions and validation');}
        catch(Exception e){rollback(sp);fail(500,'MARK 07 v2 request failed');}
    }
    private static void rollback(Savepoint sp){if(sp!=null){Database.rollback(sp);Database.releaseSavepoint(sp);}}
}