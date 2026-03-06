import { LightningElement, api } from 'lwc';

export default class ContractorReadinessChecklist extends LightningElement {
    @api readinessCheck;

    get hasCheck() {
        return this.readinessCheck != null;
    }

    get checkItems() {
        if (!this.readinessCheck) return [];
        const rc = this.readinessCheck;
        return [
            this._buildItem('Skills Match', rc.SkillsOk__c),
            this._buildItem('Certifications Current', rc.CertificationsOk__c),
            this._buildItem('Capacity Available', rc.CapacityOk__c),
            this._buildItem('Parts Confirmed', rc.PartsOk__c),
            this._buildItem('Permits on File', rc.PermitOk__c),
            this._buildItem('Access Instructions', rc.AccessOk__c)
        ];
    }

    _buildItem(label, isOk) {
        if (isOk === true) {
            return { label, icon: 'utility:check', variant: 'success' };
        }
        if (isOk === false) {
            return { label, icon: 'utility:warning', variant: 'warning' };
        }
        return { label, icon: 'utility:help', variant: '' };
    }
}
