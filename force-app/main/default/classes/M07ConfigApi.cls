@RestResource(urlMapping='/mark07/v1/config/*')
global with sharing class M07ConfigApi {
    @HttpGet global static void handleGet(){M07Api.run('config');}
    @HttpPatch global static void handlePatch(){M07Api.run('config');}
}
