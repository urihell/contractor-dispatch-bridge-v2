import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from 'lightning/uiRecordApi';
import getContractorPerformance from '@salesforce/apex/ContractorOfferController.getContractorPerformance';
import refreshContractorPerformance from '@salesforce/apex/ContractorOfferController.refreshContractorPerformance';

export default class ContractorPerformanceDashboard extends LightningElement {
    @api recordId;

    snapshot;
    isLoading = true;
    isRefreshing = false;
    _wiredResult;

    @wire(getContractorPerformance, { contractorAccountId: '$recordId' })
    wiredPerformance(result) {
        this._wiredResult = result;
        this.isLoading = false;
        if (result.data) {
            this.snapshot = result.data;
        } else if (result.error) {
            this.snapshot = null;
        }
    }

    async handleRefresh() {
        try {
            this.isRefreshing = true;
            const result = await refreshContractorPerformance({ contractorAccountId: this.recordId });
            this.snapshot = result;
            this.dispatchEvent(new ShowToastEvent({
                title: 'Success', message: 'Performance snapshot refreshed (last 30 days)', variant: 'success'
            }));
            return refreshApex(this._wiredResult);
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Error', message: error.body?.message || 'Failed to refresh', variant: 'error'
            }));
        } finally {
            this.isRefreshing = false;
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
