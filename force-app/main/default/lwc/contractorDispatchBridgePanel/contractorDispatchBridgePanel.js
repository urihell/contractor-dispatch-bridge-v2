import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { subscribe, unsubscribe, onError } from 'lightning/empApi';
import getOffersForServiceAppointment from '@salesforce/apex/ContractorOfferController.getOffersForServiceAppointment';
import getOfferDetails from '@salesforce/apex/ContractorOfferController.getOfferDetails';
import resolveWorkOrderContext from '@salesforce/apex/ContractorOfferController.resolveWorkOrderContext';
import createServiceAppointmentForWorkOrder from '@salesforce/apex/ContractorOfferController.createServiceAppointmentForWorkOrder';
import approveCounterProposal from '@salesforce/apex/ContractorOfferController.approveCounterProposal';
import rejectCounterProposal from '@salesforce/apex/ContractorOfferController.rejectCounterProposal';
import createOfferException from '@salesforce/apex/ContractorOfferController.createOfferException';
import createAndSendOffer from '@salesforce/apex/ContractorOfferController.createAndSendOffer';
import getCandidateContractors from '@salesforce/apex/ContractorOfferController.getCandidateContractors';
import cancelOffer from '@salesforce/apex/ContractorOfferController.cancelOffer';
import rerouteOffer from '@salesforce/apex/ContractorOfferController.rerouteOffer';

const WO_PREFIX = '0WO';

export default class ContractorDispatchBridgePanel extends LightningElement {
    @api recordId;
    @api objectApiName;

    currentOffer;
    offers = [];
    isLoading = true;
    slaTimeRemaining = '--:--:--';
    _slaInterval;

    // Work Order context
    _isWorkOrderContext = false;
    _resolvedServiceAppointmentId;
    _workOrderServiceAppointments = [];
    _selectedSAId;
    _noServiceAppointments = false;
    _workOrderId;

    // Cancelled offers
    cancelledOffers = [];
    _expandedCancelledIds = new Set();

    // Platform Event subscription
    _subscription = null;
    _OFFER_UPDATE_CHANNEL = '/data/ContractorWorkOffer__cChangeEvent';

    // Modal state
    showCreateOfferModal = false;
    showRerouteModal = false;
    showExceptionModal = false;
    _candidates = [];
    _selectedServiceResourceId;
    _loadingCandidates = false;
    createOfferRespondBy;
    _rerouteCandidates = [];
    _selectedRerouteResourceId;
    _loadingRerouteCandidates = false;
    exceptionType = 'Other';
    exceptionSeverity = 'Medium';
    exceptionSLAImpact = '';

    // Reject counter modal
    showRejectCounterModal = false;
    rejectCounterReason = '';

    connectedCallback() {
        this._detectContextAndLoad();
        this._subscribeToOfferUpdates();
    }

    async _detectContextAndLoad() {
        this.isLoading = true;
        const prefix = this.recordId?.substring(0, 3);

        if (this.objectApiName === 'WorkOrder' || prefix === WO_PREFIX) {
            this._isWorkOrderContext = true;
            this._workOrderId = this.recordId;
            await this._loadWorkOrderContext();
        } else {
            this._isWorkOrderContext = false;
            this._resolvedServiceAppointmentId = this.recordId;
            await this._loadOffersForSA(this.recordId);
        }
    }

    async _loadWorkOrderContext() {
        try {
            const context = await resolveWorkOrderContext({ workOrderId: this.recordId });
            this._workOrderServiceAppointments = context.serviceAppointments || [];

            if (context.hasAppointments) {
                this._noServiceAppointments = false;
                this._resolvedServiceAppointmentId = context.primaryServiceAppointmentId;
                this._selectedSAId = context.primaryServiceAppointmentId;

                const allOffers = context.offers || [];
                this.cancelledOffers = allOffers.filter(o => o.Status__c === 'Cancelled');
                this.offers = allOffers.filter(o => o.Status__c !== 'Cancelled');
                if (this.offers.length > 0) {
                    this._loadOfferDetails(this.offers[0].Id);
                } else {
                    this.isLoading = false;
                }
            } else {
                this._noServiceAppointments = true;
                this.offers = [];
                this.isLoading = false;
            }
        } catch (error) {
            this.isLoading = false;
            this._showToast('Error', error.body?.message || 'Failed to load work order context', 'error');
        }
    }

    async _loadOffersForSA(serviceAppointmentId) {
        try {
            const data = await getOffersForServiceAppointment({ serviceAppointmentId });
            this.cancelledOffers = data.filter(o => o.Status__c === 'Cancelled');
            this.offers = data.filter(o => o.Status__c !== 'Cancelled');
            if (this.offers.length > 0) {
                this._loadOfferDetails(this.offers[0].Id);
            } else {
                this.isLoading = false;
            }
        } catch (error) {
            this.isLoading = false;
            this._showToast('Error', error.body?.message || 'Failed to load offers', 'error');
        }
    }

    _loadOfferDetails(offerId) {
        getOfferDetails({ offerId })
            .then(result => {
                this.currentOffer = result;
                this.isLoading = false;
                this._startSLATimer();
            })
            .catch(error => {
                this.isLoading = false;
                this._showToast('Error', error.body?.message || 'Failed to load offer details', 'error');
            });
    }

    // --- SA selector (Work Order context) ---

    get isWorkOrderContext() {
        return this._isWorkOrderContext;
    }

    get noServiceAppointments() {
        return this._noServiceAppointments;
    }

    get hasMultipleAppointments() {
        return this._workOrderServiceAppointments.length > 1;
    }

    get appointmentOptions() {
        return this._workOrderServiceAppointments.map(sa => ({
            label: `${sa.AppointmentNumber} (${sa.Status || 'None'})`,
            value: sa.Id
        }));
    }

    get selectedSAId() {
        return this._selectedSAId;
    }

    async handleAppointmentChange(event) {
        this._selectedSAId = event.detail.value;
        this._resolvedServiceAppointmentId = this._selectedSAId;
        this.currentOffer = null;
        this.isLoading = true;
        await this._loadOffersForSA(this._selectedSAId);
    }

    async handleCreateServiceAppointment() {
        try {
            this.isLoading = true;
            const saId = await createServiceAppointmentForWorkOrder({ workOrderId: this._workOrderId });
            this._showToast('Success', 'Service Appointment created', 'success');
            this._noServiceAppointments = false;
            this._resolvedServiceAppointmentId = saId;
            this._selectedSAId = saId;
            await this._loadWorkOrderContext();
        } catch (error) {
            this.isLoading = false;
            this._showToast('Error', error.body?.message || 'Failed to create Service Appointment', 'error');
        }
    }

    // --- Offer state getters ---

    get hasOffer() {
        return this.currentOffer != null;
    }

    get hasNoOffers() {
        return !this.isLoading && !this._noServiceAppointments && this.offers.length === 0 && this.cancelledOffers.length === 0;
    }

    get hasCancelledOffers() {
        return this.cancelledOffers.length > 0;
    }

    get cancelledOffersDisplay() {
        return this.cancelledOffers.map(o => ({
            ...o,
            isExpanded: this._expandedCancelledIds.has(o.Id),
            contractorName: o.ContractorAccount__r?.Name || 'Unknown',
            toggleIcon: this._expandedCancelledIds.has(o.Id) ? 'utility:chevrondown' : 'utility:chevronright'
        }));
    }

    handleToggleCancelled(event) {
        const offerId = event.currentTarget.dataset.offerId;
        const updated = new Set(this._expandedCancelledIds);
        if (updated.has(offerId)) {
            updated.delete(offerId);
        } else {
            updated.add(offerId);
        }
        this._expandedCancelledIds = updated;
    }

    get noOffersMessage() {
        return this._isWorkOrderContext
            ? 'No contractor work offers for this work order\'s service appointments.'
            : 'No contractor work offers for this service appointment.';
    }

    get contractorName() {
        return this.currentOffer?.ContractorAccount__r?.Name || 'Unknown';
    }

    get readinessScore() {
        return this.currentOffer?.ReadinessScore__c || 0;
    }

    get riskBadgeLabel() {
        return `Risk: ${this.currentOffer?.RiskLevel__c || 'N/A'}`;
    }

    get riskBadgeClass() {
        const level = this.currentOffer?.RiskLevel__c;
        const classMap = {
            Low: 'slds-badge slds-theme_success',
            Medium: 'slds-badge slds-theme_warning',
            High: 'slds-badge slds-theme_error',
            Critical: 'slds-badge slds-theme_error'
        };
        return classMap[level] || 'slds-badge';
    }

    get slaTimerClass() {
        return this.currentOffer?.OfferSLABreached__c ? 'sla-breached' : 'sla-active';
    }

    get latestReadinessCheck() {
        const checks = this.currentOffer?.ReadinessChecks__r;
        return checks && checks.length > 0 ? checks[0] : null;
    }

    get hasCounterProposal() {
        return this.currentOffer?.CounterProposedStart__c != null;
    }

    get activeExceptions() {
        return this.currentOffer?.Exceptions__r || [];
    }

    get disableApproveCounter() {
        return this.currentOffer?.Status__c !== 'CounterProposed';
    }

    get disableRejectCounter() {
        return this.currentOffer?.Status__c !== 'CounterProposed';
    }

    get cardIconName() {
        return this._isWorkOrderContext ? 'standard:work_order' : 'standard:service_appointment';
    }

    get disableCreateOffer() {
        return !this._resolvedServiceAppointmentId || this._noServiceAppointments;
    }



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

    get exceptionSeverityOptions() {
        return [
            { label: 'Critical', value: 'Critical' },
            { label: 'High', value: 'High' },
            { label: 'Medium', value: 'Medium' },
            { label: 'Low', value: 'Low' }
        ];
    }

    // --- SLA Timer ---

    _startSLATimer() {
        this._clearSLATimer();
        if (!this.currentOffer?.RespondBy__c) return;

        this._slaInterval = setInterval(() => {
            const now = new Date();
            const deadline = new Date(this.currentOffer.RespondBy__c);
            const diff = deadline - now;

            if (diff <= 0) {
                this.slaTimeRemaining = 'BREACHED';
                this._clearSLATimer();
                return;
            }

            const hours = Math.floor(diff / 3600000);
            const minutes = Math.floor((diff % 3600000) / 60000);
            const seconds = Math.floor((diff % 60000) / 1000);
            this.slaTimeRemaining = `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
        }, 1000);
    }

    _clearSLATimer() {
        if (this._slaInterval) {
            clearInterval(this._slaInterval);
            this._slaInterval = null;
        }
    }

    disconnectedCallback() {
        this._clearSLATimer();
        this._unsubscribeFromOfferUpdates();
    }

    _subscribeToOfferUpdates() {
        onError(error => {
            console.error('empApi error:', JSON.stringify(error));
        });
        subscribe(this._OFFER_UPDATE_CHANNEL, -1, (message) => {
            this._handleOfferUpdateEvent(message);
        }).then(response => {
            this._subscription = response;
        });
    }

    _unsubscribeFromOfferUpdates() {
        if (this._subscription) {
            unsubscribe(this._subscription);
            this._subscription = null;
        }
    }

    _handleOfferUpdateEvent(message) {
        const changeEvent = message.data?.payload;
        if (!changeEvent) return;

        const changedFields = changeEvent.ChangeEventHeader?.changedFields || [];
        // Only refresh if Status changed (the key field we care about)
        if (changedFields.includes('Status__c') || changedFields.includes('LastContractorAction__c')) {
            this._refresh();
        }
    }

    // --- Dispatcher Actions ---

    async handleApproveCounter() {
        try {
            this.isLoading = true;
            await approveCounterProposal({ offerId: this.currentOffer.Id });
            this._showToast('Success', 'Counter-proposal approved', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to approve', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleRejectCounter() {
        this.showRejectCounterModal = true;
        this.rejectCounterReason = '';
    }

    handleCancelRejectCounter() {
        this.showRejectCounterModal = false;
    }

    handleRejectCounterReasonChange(event) {
        this.rejectCounterReason = event.detail.value;
    }

    async handleSubmitRejectCounter() {
        if (!this.rejectCounterReason) {
            this._showToast('Error', 'Please provide a reason for rejecting the counter-proposal.', 'error');
            return;
        }
        try {
            this.isLoading = true;
            this.showRejectCounterModal = false;
            await rejectCounterProposal({ offerId: this.currentOffer.Id, reason: this.rejectCounterReason });
            this._showToast('Success', 'Counter-proposal rejected. Offer re-issued.', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to reject', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleCancelOffer() {
        try {
            this.isLoading = true;
            await cancelOffer({ offerId: this.currentOffer.Id });
            this._showToast('Success', 'Offer cancelled', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to cancel offer', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    get disableCancelOffer() {
        const status = this.currentOffer?.Status__c;
        return status === 'Cancelled' || status === 'Expired' || status === 'Completed' || status === 'CannotComplete' || status === 'InExecution';
    }

    // --- Create Offer Modal ---

    async handleOpenCreateOffer() {
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        this.createOfferRespondBy = tomorrow.toISOString();
        this._selectedServiceResourceId = null;
        this._candidates = [];
        this.showCreateOfferModal = true;
        this._loadingCandidates = true;
        try {
            this._candidates = await getCandidateContractors({
                serviceAppointmentId: this._resolvedServiceAppointmentId,
                schedulingPolicyId: null
            });
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to load candidates', 'error');
        } finally {
            this._loadingCandidates = false;
        }
    }

    handleCandidateSelect(event) {
        this._selectedServiceResourceId = event.currentTarget.dataset.resourceId;
        this.template.querySelectorAll('.candidate-row').forEach(el => {
            el.classList.remove('selected');
        });
        event.currentTarget.classList.add('selected');
    }

    handleRespondByChange(event) {
        this.createOfferRespondBy = event.detail.value;
    }

    get hasCandidates() {
        return this._candidates.length > 0;
    }

    get showNoCandidatesMessage() {
        return !this._loadingCandidates && this._candidates.length === 0;
    }

    get loadingCandidates() {
        return this._loadingCandidates;
    }

    get disableCreateOfferSubmit() {
        return !this._selectedServiceResourceId || !this.createOfferRespondBy;
    }

    async handleCreateOffer() {
        try {
            this.showCreateOfferModal = false;
            this.isLoading = true;
            await createAndSendOffer({
                serviceAppointmentId: this._resolvedServiceAppointmentId,
                serviceResourceId: this._selectedServiceResourceId,
                respondBy: this.createOfferRespondBy
            });
            this._showToast('Success', 'Offer created and sent', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to create offer', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // --- Reroute Modal ---

    async handleOpenReroute() {
        this._selectedRerouteResourceId = null;
        this._rerouteCandidates = [];
        this.showRerouteModal = true;
        this._loadingRerouteCandidates = true;
        try {
            this._rerouteCandidates = await getCandidateContractors({
                serviceAppointmentId: this.currentOffer.ServiceAppointment__c,
                schedulingPolicyId: null
            });
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to load candidates', 'error');
        } finally {
            this._loadingRerouteCandidates = false;
        }
    }

    handleRerouteCandidateSelect(event) {
        this._selectedRerouteResourceId = event.currentTarget.dataset.resourceId;
        this.template.querySelectorAll('.reroute-candidate-row').forEach(el => {
            el.classList.remove('selected');
        });
        event.currentTarget.classList.add('selected');
    }

    get hasRerouteCandidates() {
        return this._rerouteCandidates.length > 0;
    }

    get showNoRerouteCandidatesMessage() {
        return !this._loadingRerouteCandidates && this._rerouteCandidates.length === 0;
    }

    get disableRerouteSubmit() {
        return !this._selectedRerouteResourceId;
    }

    async handleRerouteSubmit() {
        try {
            this.showRerouteModal = false;
            this.isLoading = true;
            await rerouteOffer({
                offerId: this.currentOffer.Id,
                newServiceResourceId: this._selectedRerouteResourceId
            });
            this._showToast('Success', 'Offer re-routed and sent', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to reroute', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // --- Exception Modal ---

    handleOpenException() {
        this.exceptionType = 'Other';
        this.exceptionSeverity = 'Medium';
        this.exceptionSLAImpact = '';
        this.showExceptionModal = true;
    }

    handleExceptionTypeChange(event) { this.exceptionType = event.detail.value; }
    handleExceptionSeverityChange(event) { this.exceptionSeverity = event.detail.value; }
    handleExceptionSLAImpactChange(event) { this.exceptionSLAImpact = event.detail.value; }

    async handleExceptionSubmit() {
        try {
            this.showExceptionModal = false;
            this.isLoading = true;
            await createOfferException({
                offerId: this.currentOffer.Id,
                exceptionType: this.exceptionType,
                severity: this.exceptionSeverity,
                slaImpact: this.exceptionSLAImpact
            });
            this._showToast('Success', 'Exception created', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to create exception', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleCloseModals() {
        this.showCreateOfferModal = false;
        this.showRerouteModal = false;
        this.showExceptionModal = false;
    }

    async _refresh() {
        this.currentOffer = null;
        if (this._isWorkOrderContext) {
            await this._loadWorkOrderContext();
        } else {
            await this._loadOffersForSA(this.recordId);
        }
    }

    _showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
