public with sharing class ContractorOfferExpirationBatch implements Database.Batchable<SObject>, Schedulable {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        DateTime now = DateTime.now();
        return Database.getQueryLocator([
            SELECT Id, Status__c, ServiceAppointment__c
            FROM ContractorWorkOffer__c
            WHERE RespondBy__c < :now
            AND Status__c IN ('Offered', 'Viewed')
        ]);
    }

    public void execute(Database.BatchableContext bc, List<ContractorWorkOffer__c> scope) {
        Set<Id> saIds = new Set<Id>();
        for (ContractorWorkOffer__c offer : scope) {
            offer.Status__c = 'Expired';
            if (offer.ServiceAppointment__c != null) {
                saIds.add(offer.ServiceAppointment__c);
            }
        }
        update scope;

        if (!saIds.isEmpty()) {
            List<ServiceAppointment> sasToCancel = [
                SELECT Id, Status FROM ServiceAppointment
                WHERE Id IN :saIds
                AND Status != 'Canceled'
            ];
            for (ServiceAppointment sa : sasToCancel) {
                sa.Status = 'Canceled';
            }
            update sasToCancel;
        }
    }

    public void finish(Database.BatchableContext bc) {
    }

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new ContractorOfferExpirationBatch(), 200);
    }
}
