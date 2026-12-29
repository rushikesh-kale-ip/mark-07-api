@RestResource(urlMapping='/mark07/v1/actions/*')
global with sharing class M07ActionsApi {
    @HttpGet global static void handleGet(){M07Api.run('actions');}
    @HttpPost global static void handlePost(){M07Api.run('actions');}
    @HttpPatch global static void handlePatch(){M07Api.run('actions');}
    @HttpDelete global static void handleDelete(){M07Api.run('actions');}
}
