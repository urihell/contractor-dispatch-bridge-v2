import { LightningElement, api } from 'lwc';

export default class ContractorWorkOfferCard extends LightningElement {
    @api offer;

    get contractorName() {
        return this.offer?.ContractorAccount__r?.Name || '';
    }

    get riskLabel() {
        return `Risk: ${this.offer?.RiskLevel__c}`;
    }

    get riskClass() {
        const level = this.offer?.RiskLevel__c;
        if (level === 'Low') return 'slds-badge slds-theme_success';
        if (level === 'Medium') return 'slds-badge slds-theme_warning';
        return 'slds-badge slds-theme_error';
    }

    handleClick() {
        this.dispatchEvent(new CustomEvent('select', { detail: this.offer.Id }));
    }
}
