public with sharing class ContractorFSLSchedulingService {

    public static void scheduleInFSL(Id offerId) {
        ContractorWorkOffer__c offer = [
            SELECT Id, Status__c, ServiceAppointment__c, ProposedServiceResource__c,
                   ProposedStartTime__c, ProposedEndTime__c
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        if (offer.Status__c != 'Accepted') {
            throw new ContractorDispatchException('Offer must be in Accepted status to schedule in FSL.');
        }

        if (offer.ServiceAppointment__c == null) {
            throw new ContractorDispatchException('Offer has no linked Service Appointment.');
        }

        ServiceAppointment sa = [
            SELECT Id, Status FROM ServiceAppointment
            WHERE Id = :offer.ServiceAppointment__c
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        // Set schedule times on SA before creating AssignedResource
        // (validation rules may require schedule times to exist first)
        sa.SchedStartTime = offer.ProposedStartTime__c;
        sa.SchedEndTime = offer.ProposedEndTime__c;
        sa.Status = 'Scheduled';
        update sa;

        if (offer.ProposedServiceResource__c != null) {
            List<AssignedResource> existing = [
                SELECT Id FROM AssignedResource
                WHERE ServiceAppointmentId = :sa.Id
                AND ServiceResourceId = :offer.ProposedServiceResource__c
                LIMIT 1
            ];
            if (existing.isEmpty()) {
                AssignedResource ar = new AssignedResource(
                    ServiceAppointmentId = sa.Id,
                    ServiceResourceId = offer.ProposedServiceResource__c
                );
                insert ar;
            }
        }

        offer.Status__c = 'ScheduledInFSL';
        update offer;
    }
}
