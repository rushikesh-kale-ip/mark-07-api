import {LightningElement} from 'lwc';
import confirm from 'lightning/confirm';
import status from '@salesforce/apex/M07Storage.status';
import archive from '@salesforce/apex/M07Storage.archive';
import verify from '@salesforce/apex/M07Storage.verifyArchive';
import cleanDaily from '@salesforce/apex/M07Storage.cleanDaily';
import cleanHistory from '@salesforce/apex/M07Storage.cleanHistory';
import restoreDay from '@salesforce/apex/M07Storage.restoreDay';

export default class Mark07Storage extends LightningElement {
    data = {};
    busy = false;
    checked = 0;
    day;
    message = '';
    get locked(){return this.busy || !this.checked;}
    get usage(){return this.data.capacity == null ? 'Org storage usage unavailable' :
        `Org data storage — ${this.data.used} / ${this.data.capacity} MB`;}
    connectedCallback(){this.refresh();}
    refresh(){return this.run();}
    choose(event){this.day=event.target.value;}
    archive(){return this.run(archive,'Archived');}
    verify(){return this.run(verify,'Verified');}
    restore(){return this.run(()=>restoreDay({day:this.day}),'Restored');}
    async daily(){
        if(await confirm.open({label:'Clean Daily',message:'Delete up to 25 eligible Daily records with matching History?'}))
            await this.run(cleanDaily,'Daily rows removed');
    }
    async history(){
        if(!this.locked && await confirm.open({label:'Delete verified History',message:`Remove up to ${this.checked} verified records from live History? The archive stays available.`}))
            await this.run(cleanHistory,'History rows removed');
    }
    async run(action,label){
        if(this.busy)return;
        this.busy=true;
        this.checked=0;
        this.message='';
        try {
            if(action){
                const count=await action();
                if(action===verify)this.checked=count;
                this.message=`${label} — ${count}`;
            }
            this.data=await status();
        }catch(error){this.message=error.body?.message || error.message;}
        finally{this.busy=false;}
    }
}
