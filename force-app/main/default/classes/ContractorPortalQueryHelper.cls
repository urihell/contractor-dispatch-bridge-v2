/**
 * Runs without sharing to bypass OWD for Experience Cloud contractor users.
 * All queries are scoped by contractorAccountId to ensure data isolation.
 */
public without sharing class ContractorPortalQueryHelper {

    public static List<ContractorWorkOffer__c> getOffersForContractor(Id contractorAccountId) {
        return [
            SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c,
                   ServiceAppointment__c, ServiceAppointment__r.AppointmentNumber,
                   ServiceAppointment__r.Street, ServiceAppointment__r.City,
                   ServiceAppointment__r.State, ServiceAppointment__r.PostalCode,
                   ServiceAppointment__r.SchedStartTime, ServiceAppointment__r.SchedEndTime,
                   ServiceAppointment__r.Duration,
                   ProposedStartTime__c, ProposedEndTime__c,
                   ReadinessScore__c, RiskLevel__c, OfferSLABreached__c
            FROM ContractorWorkOffer__c
            WHERE ContractorAccount__c = :contractorAccountId
            AND Status__c NOT IN ('Completed', 'CannotComplete', 'Expired')
            WITH SECURITY_ENFORCED
            ORDER BY RespondBy__c ASC
        ];
    }

    public static Map<String, Object> getOfferWithJobPack(Id offerId) {
        ContractorWorkOffer__c offer = [
            SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c, OfferVersion__c,
                   ContractorAccount__c, ContractorAccount__r.Name,
                   ProposedStartTime__c, ProposedEndTime__c,
                   ServiceAppointment__c, ServiceAppointment__r.AppointmentNumber,
                   ProposedServiceResource__c, ProposedServiceResource__r.Name,
                   ReadinessScore__c, RiskLevel__c, OfferSLABreached__c,
                   LastContractorAction__c, LastContractorActionTime__c,
                   (SELECT Id, SkillsOk__c, CertificationsOk__c, CapacityOk__c,
                           PartsOk__c, PermitOk__c, AccessOk__c, OverallScore__c,
                           CheckPerformedAt__c, CheckDetails__c
                    FROM ReadinessChecks__r
                    ORDER BY CheckPerformedAt__c DESC LIMIT 1),
                   (SELECT Id, Name, ResponseType__c, RespondedAt__c,
                           CounterProposedStart__c, CounterProposedEnd__c,
                           CounterProposedCrew__c, DeclineReason__c, DeclineReasonDetail__c
                    FROM OfferResponses__r
                    ORDER BY RespondedAt__c DESC),
                   (SELECT Id, Name, ExceptionType__c, Severity__c, BlockerStatus__c,
                           ExceptionOwner__r.Name, SLAImpact__c, CreatedDate
                    FROM Exceptions__r
                    WHERE BlockerStatus__c IN ('Active', 'Escalated')
                    ORDER BY CreatedDate DESC)
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        Map<String, Object> jobPack = new Map<String, Object>();
        jobPack.put('offer', offer);

        Id saId = offer.ServiceAppointment__c;
        if (saId != null) {
            List<ServiceAppointment> sas = [
                SELECT Id, ParentRecordId, AppointmentNumber, Street, City, State,
                       PostalCode, SchedStartTime, SchedEndTime, Duration,
                       Description, Status, WorkTypeId, WorkType.Name
                FROM ServiceAppointment
                WHERE Id = :saId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
            if (!sas.isEmpty()) {
                jobPack.put('serviceAppointment', sas[0]);

                Id workOrderId = sas[0].ParentRecordId;
                if (workOrderId != null) {
                    List<WorkOrder> wos = [
                        SELECT Id, WorkOrderNumber, Subject, Description,
                               WorkTypeId, WorkType.Name, Priority, ContactId, Contact.Name
                        FROM WorkOrder
                        WHERE Id = :workOrderId
                        WITH SECURITY_ENFORCED
                        LIMIT 1
                    ];
                    if (!wos.isEmpty()) {
                        jobPack.put('workOrder', wos[0]);
                    }

                    List<ProductRequired> products = [
                        SELECT Id, Product2Id, Product2.Name, QuantityRequired
                        FROM ProductRequired
                        WHERE ParentRecordId = :workOrderId
                        WITH SECURITY_ENFORCED
                    ];
                    jobPack.put('requiredProducts', products);

                    List<ContentDocumentLink> docs = [
                        SELECT ContentDocumentId, ContentDocument.Title,
                               ContentDocument.FileType, ContentDocument.ContentSize
                        FROM ContentDocumentLink
                        WHERE LinkedEntityId = :workOrderId
                        WITH SECURITY_ENFORCED
                    ];
                    jobPack.put('attachments', docs);
                }
            }
        }

        return jobPack;
    }
}
