@RestResource(urlMapping='/mark07/v1/progress/*')
global with sharing class M07ProgressApi {
    @HttpGet global static void handleGet(){M07Api.run('progress');}
}
