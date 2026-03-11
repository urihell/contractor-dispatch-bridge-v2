/**
 * Runs without sharing to bypass OWD for Experience Cloud contractor users.
 * Does NOT use WITH SECURITY_ENFORCED — portal users lack FLS on standard
 * object fields and relationship lookups (ServiceResource, User, etc.).
 * All queries are scoped by contractorAccountId or offerId to ensure data isolation.
 */
public without sharing class ContractorPortalQueryHelper {

    public static Map<String, Object> resolveCurrentContractor() {
        Id userId = UserInfo.getUserId();
        List<ServiceResource> resources = [
            SELECT Id, Name, AccountId, Account.Name
            FROM ServiceResource
            WHERE RelatedRecordId = :userId AND IsActive = true
            LIMIT 1
        ];
        Map<String, Object> result = new Map<String, Object>();
        if (!resources.isEmpty()) {
            ServiceResource sr = resources[0];
            result.put('serviceResourceId', sr.Id);
            result.put('serviceResourceName', sr.Name);
            result.put('accountId', sr.AccountId);
            result.put('accountName', sr.Account?.Name);
        }
        return result;
    }

    public static List<ContractorWorkOffer__c> getOffersForContractor(Id contractorAccountId) {
        return [
            SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c,
                   ServiceAppointment__c, ServiceAppointment__r.AppointmentNumber,
                   ServiceAppointment__r.ParentRecordId,
                   ProposedStartTime__c, ProposedEndTime__c,
                   ReadinessScore__c, RiskLevel__c, OfferSLABreached__c
            FROM ContractorWorkOffer__c
            WHERE ContractorAccount__c = :contractorAccountId
            AND Status__c NOT IN ('Completed', 'CannotComplete', 'Expired')
            ORDER BY RespondBy__c ASC
        ];
    }

    public static Map<String, Object> getOfferWithJobPack(Id offerId) {
        ContractorWorkOffer__c offer = [
            SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c, OfferVersion__c,
                   ContractorAccount__c, ContractorAccount__r.Name,
                   ProposedStartTime__c, ProposedEndTime__c,
                   ServiceAppointment__c, ServiceAppointment__r.AppointmentNumber,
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
                           SLAImpact__c, CreatedDate
                    FROM Exceptions__r
                    WHERE BlockerStatus__c IN ('Active', 'Escalated')
                    ORDER BY CreatedDate DESC)
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
            LIMIT 1
        ];

        Map<String, Object> jobPack = new Map<String, Object>();
        jobPack.put('offer', offer);

        Id saId = offer.ServiceAppointment__c;
        if (saId != null) {
            try {
                List<ServiceAppointment> sas = [
                    SELECT Id, ParentRecordId, AppointmentNumber, Street, City, State,
                           PostalCode, SchedStartTime, SchedEndTime, Duration,
                           Description, Status
                    FROM ServiceAppointment
                    WHERE Id = :saId
                    LIMIT 1
                ];
                if (!sas.isEmpty()) {
                    jobPack.put('serviceAppointment', sas[0]);

                    Id workOrderId = sas[0].ParentRecordId;
                    if (workOrderId != null) {
                        try {
                            List<WorkOrder> wos = [
                                SELECT Id, WorkOrderNumber, Subject, Description, Priority
                                FROM WorkOrder
                                WHERE Id = :workOrderId
                                LIMIT 1
                            ];
                            if (!wos.isEmpty()) {
                                jobPack.put('workOrder', wos[0]);
                            }
                        } catch (Exception e) {
                            // Portal user may lack WorkOrder access
                        }

                        try {
                            List<ProductRequired> products = [
                                SELECT Id, Product2Id, Product2.Name, QuantityRequired
                                FROM ProductRequired
                                WHERE ParentRecordId = :workOrderId
                            ];
                            jobPack.put('requiredProducts', products);
                        } catch (Exception e) {
                            jobPack.put('requiredProducts', new List<ProductRequired>());
                        }

                        try {
                            List<ContentDocumentLink> docs = [
                                SELECT ContentDocumentId, ContentDocument.Title,
                                       ContentDocument.FileType, ContentDocument.ContentSize
                                FROM ContentDocumentLink
                                WHERE LinkedEntityId = :workOrderId
                            ];
                            jobPack.put('attachments', docs);
                        } catch (Exception e) {
                            jobPack.put('attachments', new List<ContentDocumentLink>());
                        }
                    }
                }
            } catch (Exception e) {
                // Portal user may lack ServiceAppointment access
            }
        }

        return jobPack;
    }
}
