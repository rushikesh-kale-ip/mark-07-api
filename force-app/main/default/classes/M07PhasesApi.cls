@RestResource(urlMapping='/mark07/v1/phases/*')
global with sharing class M07PhasesApi {
    @HttpGet global static void handleGet(){M07Api.run('phases');}
    @HttpPost global static void handlePost(){M07Api.run('phases');}
    @HttpPatch global static void handlePatch(){M07Api.run('phases');}
}
