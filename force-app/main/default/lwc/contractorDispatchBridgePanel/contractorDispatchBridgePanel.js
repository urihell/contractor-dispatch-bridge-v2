import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getOffersForServiceAppointment from '@salesforce/apex/ContractorOfferController.getOffersForServiceAppointment';
import getOfferDetails from '@salesforce/apex/ContractorOfferController.getOfferDetails';
import resolveWorkOrderContext from '@salesforce/apex/ContractorOfferController.resolveWorkOrderContext';
import createServiceAppointmentForWorkOrder from '@salesforce/apex/ContractorOfferController.createServiceAppointmentForWorkOrder';
import approveCounterProposal from '@salesforce/apex/ContractorOfferController.approveCounterProposal';
import rejectCounterProposal from '@salesforce/apex/ContractorOfferController.rejectCounterProposal';
import createOfferException from '@salesforce/apex/ContractorOfferController.createOfferException';
import createAndSendOffer from '@salesforce/apex/ContractorOfferController.createAndSendOffer';
import scheduleOfferInFSL from '@salesforce/apex/ContractorOfferController.scheduleOfferInFSL';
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

    // Modal state
    showCreateOfferModal = false;
    showRerouteModal = false;
    showExceptionModal = false;
    _createOfferAccountId;
    createOfferRespondBy;
    _rerouteAccountId;
    exceptionType = 'Other';
    exceptionSeverity = 'Medium';
    exceptionSLAImpact = '';

    connectedCallback() {
        this._detectContextAndLoad();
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

                const offers = context.offers || [];
                this.offers = offers;
                if (offers.length > 0) {
                    this._loadOfferDetails(offers[0].Id);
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
            this.offers = data;
            if (data.length > 0) {
                this._loadOfferDetails(data[0].Id);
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
        return !this.isLoading && !this._noServiceAppointments && this.offers.length === 0;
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

    get hasResponses() {
        return this.currentOffer?.OfferResponses__r?.length > 0;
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

    get disableCreateOfferSubmit() {
        return !this._createOfferAccountId || !this.createOfferRespondBy;
    }

    get disableRerouteSubmit() {
        return !this._rerouteAccountId;
    }

    get disableScheduleInFSL() {
        return this.currentOffer?.Status__c !== 'Accepted';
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

    async handleRejectCounter() {
        try {
            this.isLoading = true;
            await rejectCounterProposal({ offerId: this.currentOffer.Id });
            this._showToast('Success', 'Counter-proposal rejected. Offer re-issued.', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to reject', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // --- Schedule in FSL ---

    async handleScheduleInFSL() {
        try {
            this.isLoading = true;
            await scheduleOfferInFSL({ offerId: this.currentOffer.Id });
            this._showToast('Success', 'Offer scheduled in Field Service', 'success');
            await this._refresh();
        } catch (error) {
            this._showToast('Error', error.body?.message || 'Failed to schedule', 'error');
        } finally {
            this.isLoading = false;
        }
    }

    // --- Create Offer Modal ---

    handleOpenCreateOffer() {
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        this.createOfferRespondBy = tomorrow.toISOString();
        this._createOfferAccountId = null;
        this.showCreateOfferModal = true;
    }

    handleContractorAccountSelect(event) {
        this._createOfferAccountId = event.detail.recordId;
    }

    handleRespondByChange(event) {
        this.createOfferRespondBy = event.detail.value;
    }

    async handleCreateOffer() {
        try {
            this.showCreateOfferModal = false;
            this.isLoading = true;
            await createAndSendOffer({
                serviceAppointmentId: this._resolvedServiceAppointmentId,
                contractorAccountId: this._createOfferAccountId,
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

    handleOpenReroute() {
        this._rerouteAccountId = null;
        this.showRerouteModal = true;
    }

    handleRerouteAccountSelect(event) {
        this._rerouteAccountId = event.detail.recordId;
    }

    async handleRerouteSubmit() {
        try {
            this.showRerouteModal = false;
            this.isLoading = true;
            await rerouteOffer({
                offerId: this.currentOffer.Id,
                newContractorAccountId: this._rerouteAccountId
            });
            this._showToast('Success', 'Offer re-routed to new contractor', 'success');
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
