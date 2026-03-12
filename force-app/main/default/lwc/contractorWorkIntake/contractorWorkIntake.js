import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import resolveCurrentContractor from '@salesforce/apex/ContractorOfferController.resolveCurrentContractor';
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

export default class ContractorWorkIntake extends NavigationMixin(LightningElement) {
    @api contractorAccountId;
    _contractorAccountId;
    _contractorName;

    offers = [];
    isLoading = true;
    activeFilter = 'All';
    selectedOffer = null;
    jobPack = {};
    errorMessage = '';
    successMessage = '';

    // Sort
    sortField = 'RespondBy__c';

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

    _pollInterval;

    connectedCallback() {
        this._loadContractorAndOffers();
        this._startPolling();
    }

    disconnectedCallback() {
        this._stopPolling();
    }

    _startPolling() {
        this._pollInterval = setInterval(() => {
            if (this._contractorAccountId) {
                this._refreshOffers();
            }
        }, 10000);
    }

    _stopPolling() {
        if (this._pollInterval) {
            clearInterval(this._pollInterval);
            this._pollInterval = null;
        }
    }

    async _loadContractorAndOffers() {
        this.isLoading = true;
        try {
            if (this.contractorAccountId) {
                this._contractorAccountId = this.contractorAccountId;
            } else {
                const contractor = await resolveCurrentContractor();
                if (!contractor || !contractor.accountId) {
                    this.isLoading = false;
                    this.errorMessage = 'No Service Resource linked to your user. Contact your administrator.';
                    return;
                }
                this._contractorAccountId = contractor.accountId;
                this._contractorName = contractor.accountName || contractor.serviceResourceName;
            }
            await this._refreshOffers();
        } catch (error) {
            this.isLoading = false;
            this.errorMessage = error.body?.message || 'Failed to resolve contractor';
        }
    }

    get filteredOffers() {
        const statuses = FILTER_MAP[this.activeFilter];
        const nonCancelled = this.offers.filter(o => o.Status__c !== 'Cancelled');
        const filtered = statuses ? nonCancelled.filter(o => statuses.includes(o.Status__c)) : nonCancelled;

        const sortVal = this.sortField;
        const desc = sortVal.endsWith('_desc');
        const field = desc ? sortVal.replace('_desc', '') : sortVal;
        const list = [...filtered].sort((a, b) => {
            const valA = a[field] || '';
            const valB = b[field] || '';
            if (valA < valB) return desc ? 1 : -1;
            if (valA > valB) return desc ? -1 : 1;
            return 0;
        });

        const ACCEPTED_STATUSES = ['Accepted', 'ScheduledInFSL', 'InExecution'];
        return list.map(o => {
            const woId = o.ServiceAppointment__r?.ParentRecordId;
            const isAccepted = ACCEPTED_STATUSES.includes(o.Status__c);
            return {
                ...o,
                cardClass: 'slds-box slds-m-bottom_small offer-card' +
                    (o.Status__c === 'Declined' || o.Status__c === 'Expired' ? ' offer-declined' : ''),
                showWorkOrderLink: isAccepted && !!woId
            };
        });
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

    get counterRejectionNotice() {
        const responses = this.selectedOffer?.OfferResponses__r;
        if (!responses || responses.length === 0) return null;
        const latest = responses[0];
        if (latest.ResponseType__c === 'CounterRejected') {
            return latest.DeclineReasonDetail__c || 'Your counter-proposal was not accepted.';
        }
        return null;
    }

    get hasCounterRejection() {
        return !!this.counterRejectionNotice;
    }

    get cardTitle() {
        return this._contractorName ? `Work Offers - ${this._contractorName}` : 'My Work Offers';
    }

    get hasError() {
        return !!this.errorMessage;
    }

    get hasSuccess() {
        return !!this.successMessage;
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

    handleWorkOrderClick(event) {
        event.preventDefault();
        event.stopPropagation();
        const woId = event.currentTarget.dataset.woId;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: woId,
                objectApiName: 'WorkOrder',
                actionName: 'view'
            }
        });
    }

    get sortOptions() {
        return [
            { label: 'Deadline (soonest)', value: 'RespondBy__c' },
            { label: 'Deadline (latest)', value: 'RespondBy__c_desc' },
            { label: 'Date Offered (newest)', value: 'OfferedAt__c_desc' },
            { label: 'Date Offered (oldest)', value: 'OfferedAt__c' },
            { label: 'Status', value: 'Status__c' }
        ];
    }

    handleSortChange(event) {
        this.sortField = event.detail.value;
    }

    handleDismissMessage() {
        this.errorMessage = '';
        this.successMessage = '';
    }

    async handleSelectOffer(event) {
        const offerId = event.currentTarget.dataset.offerId;
        this.isLoading = true;
        this.errorMessage = '';
        try {
            this.jobPack = await getOfferWithJobPack({ offerId });
            this.selectedOffer = this.jobPack.offer;
        } catch (error) {
            this.errorMessage = error.body?.message || error.message || 'Failed to load job pack';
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
        this.errorMessage = '';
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
            this.successMessage = 'Offer accepted';
            this.handleCloseDetail();
            await this._refreshOffers();
        } catch (error) {
            this.errorMessage = error.body?.message || error.message || 'Failed to accept';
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
            this.errorMessage = 'Please select a decline reason';
            return;
        }
        this.isLoading = true;
        this.errorMessage = '';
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
            this.successMessage = 'Offer declined';
            this.showDeclineModal = false;
            this.handleCloseDetail();
            await this._refreshOffers();
        } catch (error) {
            this.errorMessage = error.body?.message || error.message || 'Failed to decline';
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
            this.errorMessage = 'Please provide both start and end times';
            return;
        }
        this.isLoading = true;
        this.errorMessage = '';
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
            this.successMessage = 'Counter-proposal submitted';
            this.showCounterModal = false;
            this.handleCloseDetail();
            await this._refreshOffers();
        } catch (error) {
            this.errorMessage = error.body?.message || error.message || 'Failed to submit counter';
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
            this.errorMessage = 'Please select exception type and severity';
            return;
        }
        this.isLoading = true;
        this.errorMessage = '';
        try {
            await createOfferException({
                offerId: this.selectedOffer.Id,
                exceptionType: this.exceptionType,
                severity: this.exceptionSeverity,
                slaImpact: this.exceptionSlaImpact
            });
            this.successMessage = 'Exception reported';
            this.showExceptionModal = false;
            this.handleCloseDetail();
            await this._refreshOffers();
        } catch (error) {
            this.errorMessage = error.body?.message || error.message || 'Failed to report exception';
        } finally {
            this.isLoading = false;
        }
    }

    async _refreshOffers() {
        try {
            this.offers = await getOffersForContractor({ contractorAccountId: this._contractorAccountId });
        } catch (e) {
            // Silent refresh failure
        } finally {
            this.isLoading = false;
        }
    }
}
