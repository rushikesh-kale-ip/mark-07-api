@RestResource(urlMapping='/mark07/v1/profile/*')
global with sharing class M07ProfileApi {
    @HttpGet global static void handleGet(){M07Api.run('profile');}
    @HttpPatch global static void handlePatch(){M07Api.run('profile');}
}
