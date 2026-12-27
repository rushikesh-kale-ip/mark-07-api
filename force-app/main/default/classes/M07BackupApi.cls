@RestResource(urlMapping='/mark07/v1/backup/*')
global with sharing class M07BackupApi {
    @HttpGet global static void handleGet(){M07Api.run('backup');}
    @HttpPost global static void handlePost(){M07Api.run('backup');}
}
