import { LightningElement, api, wire } from 'lwc';
import getContractorPerformance from '@salesforce/apex/ContractorOfferController.getContractorPerformance';

export default class ContractorPerformanceDashboard extends LightningElement {
    @api recordId;

    snapshot;
    isLoading = true;

    @wire(getContractorPerformance, { contractorAccountId: '$recordId' })
    wiredPerformance({ data, error }) {
        this.isLoading = false;
        if (data) {
            this.snapshot = data;
        } else if (error) {
            this.snapshot = null;
        }
    }

    get hasNoData() {
        return !this.isLoading && !this.snapshot;
    }

    get formattedAcceptanceRate() {
        return this.snapshot?.AcceptanceRate__c != null
            ? `${this.snapshot.AcceptanceRate__c.toFixed(1)}%`
            : '--';
    }

    get formattedResponseTime() {
        const mins = this.snapshot?.MedianResponseTimeMinutes__c;
        if (mins == null) return '--';
        if (mins < 60) return `${mins.toFixed(0)} min`;
        return `${(mins / 60).toFixed(1)} hrs`;
    }

    get formattedScheduleAdherence() {
        return this.snapshot?.ScheduleAdherence__c != null
            ? `${this.snapshot.ScheduleAdherence__c.toFixed(1)}%`
            : '--';
    }

    get formattedCSAT() {
        return this.snapshot?.CSATProxy__c != null
            ? `${this.snapshot.CSATProxy__c.toFixed(2)} / 5`
            : '--';
    }

    get formattedCannotComplete() {
        return this.snapshot?.CannotCompleteRate__c != null
            ? `${this.snapshot.CannotCompleteRate__c.toFixed(1)}%`
            : '--';
    }
}
