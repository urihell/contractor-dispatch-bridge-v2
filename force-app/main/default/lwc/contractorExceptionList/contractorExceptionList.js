import { LightningElement, api } from 'lwc';

const SEVERITY_CONFIG = {
    Critical: { icon: 'utility:error', variant: 'error' },
    High: { icon: 'utility:warning', variant: 'warning' },
    Medium: { icon: 'utility:info', variant: '' },
    Low: { icon: 'utility:info_alt', variant: '' }
};

export default class ContractorExceptionList extends LightningElement {
    _exceptions = [];

    @api
    get exceptions() {
        return this._exceptions;
    }

    set exceptions(value) {
        this._exceptions = (value || []).map(exc => {
            const config = SEVERITY_CONFIG[exc.Severity__c] || SEVERITY_CONFIG.Low;
            return {
                ...exc,
                _icon: config.icon,
                _variant: config.variant,
                _ownerName: exc.ExceptionOwner__r?.Name
            };
        });
    }

    get hasExceptions() {
        return this._exceptions.length > 0;
    }
}
