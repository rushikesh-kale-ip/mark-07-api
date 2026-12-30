@RestResource(urlMapping='/mark07/v1/plans/*')
global with sharing class M07PlansApi {
    @HttpGet global static void handleGet(){M07Api.run('plans');}
    @HttpPost global static void handlePost(){M07Api.run('plans');}
    @HttpPatch global static void handlePatch(){M07Api.run('plans');}
    @HttpDelete global static void handleDelete(){M07Api.run('plans');}
}
