@RestResource(urlMapping='/mark07/v1/calendar/*')
global with sharing class M07CalendarApi {
    @HttpGet global static void handleGet(){M07Api.run('calendar');}
}
