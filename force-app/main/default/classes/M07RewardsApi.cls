@RestResource(urlMapping='/mark07/v1/rewards/*')
global with sharing class M07RewardsApi {
    @HttpGet global static void handleGet(){M07Api.run('rewards');}
}
