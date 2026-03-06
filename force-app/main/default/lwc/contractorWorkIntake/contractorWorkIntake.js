import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import getOffersForContractor from '@salesforce/apex/ContractorOfferController.getOffersForContractor';
import getOfferWithJobPack from '@salesforce/apex/ContractorOfferController.getOfferWithJobPack';
import submitResponse from '@salesforce/apex/ContractorOfferController.submitResponse';
import createOfferException from '@salesforce/apex/ContractorOfferController.createOfferException';

const FILTER_MAP = {
    All: null,
    New: ['Offered'],
    Pending: ['Viewed', 'CounterProposed'],
    Accepted: ['Accepted', 'ScheduledInFSL', 'InExecution'],
    Attention: ['ExceptionRaised', 'CounterProposed']
};

export default class ContractorWorkIntake extends LightningElement {
    @api contractorAccountId;

    offers = [];
    isLoading = true;
    activeFilter = 'All';
    selectedOffer = null;
    jobPack = {};
    _wiredResult;

    // Decline modal
    showDeclineModal = false;
    declineReason = '';
    declineDetail = '';

    // Counter modal
    showCounterModal = false;
    counterStart = '';
    counterEnd = '';
    counterCrew = '';

    // Exception modal
    showExceptionModal = false;
    exceptionType = '';
    exceptionSeverity = '';
    exceptionSlaImpact = '';

    @wire(getOffersForContractor, { contractorAccountId: '$contractorAccountId' })
    wiredOffers(result) {
        this._wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.offers = data;
            this.isLoading = false;
        } else if (error) {
            this.isLoading = false;
            this._showToast('Error', error.body?.message || 'Failed to load offers', 'error');
        }
    }

    get filteredOffers() {
        const statuses = FILTER_MAP[this.activeFilter];
        if (!statuses) return this.offers;
        return this.offers.filter(o => statuses.includes(o.Status__c));
    }

    get hasNoOffers() {
        return !this.isLoading && this.filteredOffers.length === 0;
    }

    get hasRequiredProducts() {
        return this.jobPack?.requiredProducts?.length > 0;
    }

    get hasAttachments() {
        return this.jobPack?.attachments?.length > 0;
    }

    // Filter button variants
    get allVariant() { return this.activeFilter === 'All' ? 'brand' : 'neutral'; }
    get newVariant() { return this.activeFilter === 'New' ? 'brand' : 'neutral'; }
    get pendingVariant() { return this.activeFilter === 'Pending' ? 'brand' : 'neutral'; }
    get acceptedVariant() { return this.activeFilter === 'Accepted' ? 'brand' : 'neutral'; }
    get attentionVariant() { return this.activeFilter === 'Attention' ? 'brand' : 'neutral'; }

    handleFilterAll() { this.activeFilter = 'All'; }
    handleFilterNew() { this.activeFilter = 'New'; }
    handleFilterPending() { this.activeFilter = 'Pending'; }
    handleFilterAccepted() { this.activeFilter = 'Accepted'; }
    handleFilterAttention() { this.activeFilter = 'Attention'; }

    async handleSelectOffer(event) {
        const offerId = event.currentTarget.dataset.offerId;
        this.isLoading = true;
        try {
            this.jobPack = await getOfferWithJobPack({ offerId });
            this.selectedOffer = this.jobPack.offer;
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to load job pack', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleCloseDetail() {
        this.selectedOffer = null;
        this.jobPack = {};
    }

    // Accept
    async handleAccept() {
        this.isLoading = true;
        try {
            await submitResponse({
                offerId: this.selectedOffer.Id,
                responseType: 'Accept',
                counterStart: null,
                counterEnd: null,
                crew: null,
                declineReason: null,
                detail: null
            });
            this._showToast('Success', 'Offer accepted', 'success');
            this.handleCloseDetail();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to accept', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Decline
    handleShowDecline() { this.showDeclineModal = true; }
    handleCancelDecline() { this.showDeclineModal = false; }
    handleDeclineReasonChange(event) { this.declineReason = event.detail.value; }
    handleDeclineDetailChange(event) { this.declineDetail = event.detail.value; }

    get declineReasonOptions() {
        return [
            { label: 'No Capacity', value: 'NoCapacity' },
            { label: 'Missing Certification', value: 'MissingCertification' },
            { label: 'Too Far', value: 'TooFar' },
            { label: 'Parts Unavailable', value: 'PartsUnavailable' },
            { label: 'Other', value: 'Other' }
        ];
    }

    async handleSubmitDecline() {
        if (!this.declineReason) {
            this._showToast('Error', 'Please select a decline reason', 'error');
            return;
        }
        this.isLoading = true;
        try {
            await submitResponse({
                offerId: this.selectedOffer.Id,
                responseType: 'Decline',
                counterStart: null,
                counterEnd: null,
                crew: null,
                declineReason: this.declineReason,
                detail: this.declineDetail
            });
            this._showToast('Success', 'Offer declined', 'success');
            this.showDeclineModal = false;
            this.handleCloseDetail();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to decline', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Counter Propose
    handleShowCounter() { this.showCounterModal = true; }
    handleCancelCounter() { this.showCounterModal = false; }
    handleCounterStartChange(event) { this.counterStart = event.detail.value; }
    handleCounterEndChange(event) { this.counterEnd = event.detail.value; }
    handleCounterCrewChange(event) { this.counterCrew = event.detail.value; }

    async handleSubmitCounter() {
        if (!this.counterStart || !this.counterEnd) {
            this._showToast('Error', 'Please provide both start and end times', 'error');
            return;
        }
        this.isLoading = true;
        try {
            await submitResponse({
                offerId: this.selectedOffer.Id,
                responseType: 'Counter',
                counterStart: this.counterStart,
                counterEnd: this.counterEnd,
                crew: this.counterCrew,
                declineReason: null,
                detail: null
            });
            this._showToast('Success', 'Counter-proposal submitted', 'success');
            this.showCounterModal = false;
            this.handleCloseDetail();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to submit counter', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // Exception
    handleShowException() { this.showExceptionModal = true; }
    handleCancelException() { this.showExceptionModal = false; }
    handleExceptionTypeChange(event) { this.exceptionType = event.detail.value; }
    handleExceptionSeverityChange(event) { this.exceptionSeverity = event.detail.value; }
    handleExceptionSlaChange(event) { this.exceptionSlaImpact = event.detail.value; }

    get exceptionTypeOptions() {
        return [
            { label: 'Parts', value: 'Parts' },
            { label: 'Access', value: 'Access' },
            { label: 'Permit', value: 'Permit' },
            { label: 'Capacity', value: 'Capacity' },
            { label: 'Scope Mismatch', value: 'ScopeMismatch' },
            { label: 'Safety', value: 'Safety' },
            { label: 'Other', value: 'Other' }
        ];
    }

    get severityOptions() {
        return [
            { label: 'Low', value: 'Low' },
            { label: 'Medium', value: 'Medium' },
            { label: 'High', value: 'High' },
            { label: 'Critical', value: 'Critical' }
        ];
    }

    async handleSubmitException() {
        if (!this.exceptionType || !this.exceptionSeverity) {
            this._showToast('Error', 'Please select exception type and severity', 'error');
            return;
        }
        this.isLoading = true;
        try {
            await createOfferException({
                offerId: this.selectedOffer.Id,
                exceptionType: this.exceptionType,
                severity: this.exceptionSeverity,
                slaImpact: this.exceptionSlaImpact
            });
            this._showToast('Success', 'Exception reported', 'success');
            this.showExceptionModal = false;
            this.handleCloseDetail();
            await refreshApex(this._wiredResult);
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to report exception', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    _showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
