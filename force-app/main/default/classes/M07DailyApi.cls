@RestResource(urlMapping='/mark07/v1/daily/*')
global with sharing class M07DailyApi {
    @HttpGet global static void handleGet(){M07Api.run('daily');}
    @HttpPut global static void handlePut(){M07Api.run('daily');}
}
