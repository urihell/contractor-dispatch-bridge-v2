public with sharing class ContractorOfferController {

    @AuraEnabled(cacheable=true)
    public static ContractorWorkOffer__c getOfferDetails(Id offerId) {
        try {
            return [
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
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ContractorWorkOffer__c> getOffersForServiceAppointment(Id serviceAppointmentId) {
        try {
            return [
                SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c,
                       ContractorAccount__c, ContractorAccount__r.Name,
                       ReadinessScore__c, RiskLevel__c, OfferSLABreached__c,
                       LastContractorAction__c, LastContractorActionTime__c
                FROM ContractorWorkOffer__c
                WHERE ServiceAppointment__c = :serviceAppointmentId
                WITH SECURITY_ENFORCED
                ORDER BY CreatedDate DESC
            ];
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Object> resolveWorkOrderContext(Id workOrderId) {
        try {
            Map<String, Object> context = new Map<String, Object>();

            List<ServiceAppointment> appointments = [
                SELECT Id, AppointmentNumber, Status, SchedStartTime, SchedEndTime, Duration
                FROM ServiceAppointment
                WHERE ParentRecordId = :workOrderId
                WITH SECURITY_ENFORCED
                ORDER BY CreatedDate DESC
            ];

            context.put('workOrderId', workOrderId);
            context.put('serviceAppointments', appointments);
            context.put('hasAppointments', !appointments.isEmpty());

            if (!appointments.isEmpty()) {
                context.put('primaryServiceAppointmentId', appointments[0].Id);

                Set<Id> saIds = new Set<Id>();
                for (ServiceAppointment sa : appointments) {
                    saIds.add(sa.Id);
                }

                List<ContractorWorkOffer__c> offers = [
                    SELECT Id, Name, Status__c, OfferedAt__c, RespondBy__c,
                           ContractorAccount__c, ContractorAccount__r.Name,
                           ServiceAppointment__c, ServiceAppointment__r.AppointmentNumber,
                           ReadinessScore__c, RiskLevel__c, OfferSLABreached__c,
                           LastContractorAction__c, LastContractorActionTime__c
                    FROM ContractorWorkOffer__c
                    WHERE ServiceAppointment__c IN :saIds
                    WITH SECURITY_ENFORCED
                    ORDER BY CreatedDate DESC
                ];
                context.put('offers', offers);
            }

            return context;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static Id createServiceAppointmentForWorkOrder(Id workOrderId) {
        try {
            WorkOrder wo = [
                SELECT Id, WorkTypeId, WorkType.EstimatedDuration, StartDate, EndDate
                FROM WorkOrder
                WHERE Id = :workOrderId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            Decimal duration = 60;
            if (wo.WorkTypeId != null && wo.WorkType.EstimatedDuration != null) {
                duration = wo.WorkType.EstimatedDuration;
            }

            DateTime earliest = wo.StartDate != null
                ? DateTime.newInstance(wo.StartDate.year(), wo.StartDate.month(), wo.StartDate.day(), 8, 0, 0)
                : DateTime.now();
            DateTime dueDate = wo.EndDate != null
                ? DateTime.newInstance(wo.EndDate.year(), wo.EndDate.month(), wo.EndDate.day(), 17, 0, 0)
                : earliest.addDays(7);

            ServiceAppointment sa = new ServiceAppointment(
                ParentRecordId = workOrderId,
                EarliestStartTime = earliest,
                DueDate = dueDate,
                Duration = duration,
                Status = 'None'
            );
            insert sa;
            return sa.Id;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static Map<String, Object> resolveCurrentContractor() {
        try {
            return ContractorPortalQueryHelper.resolveCurrentContractor();
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<ContractorWorkOffer__c> getOffersForContractor(Id contractorAccountId) {
        try {
            return ContractorPortalQueryHelper.getOffersForContractor(contractorAccountId);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static Map<String, Object> getOfferWithJobPack(Id offerId) {
        try {
            Map<String, Object> jobPack = ContractorPortalQueryHelper.getOfferWithJobPack(offerId);
            ContractorWorkOffer__c offer = (ContractorWorkOffer__c) jobPack.get('offer');
            if (offer != null && offer.Status__c == 'Offered') {
                ContractorWorkOfferService.markViewed(offerId);
                offer.Status__c = 'Viewed';
                jobPack.put('offer', offer);
            }
            return jobPack;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static void submitResponse(
        Id offerId,
        String responseType,
        DateTime counterStart,
        DateTime counterEnd,
        String crew,
        String declineReason,
        String detail
    ) {
        try {
            if (responseType == 'Accept') {
                ContractorWorkOfferService.acceptOffer(offerId, null);
            } else if (responseType == 'Decline') {
                ContractorWorkOfferService.declineOffer(offerId, declineReason, detail);
            } else if (responseType == 'Counter') {
                ContractorWorkOfferService.counterPropose(offerId, counterStart, counterEnd, crew);
            }
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static void approveCounterProposal(Id offerId) {
        try {
            ContractorWorkOfferService.approveCounter(offerId);
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static void rejectCounterProposal(Id offerId) {
        try {
            ContractorWorkOfferService.rejectCounter(offerId);
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static ContractorException__c createOfferException(
        Id offerId,
        String exceptionType,
        String severity,
        String slaImpact
    ) {
        try {
            ContractorWorkOffer__c offer = [
                SELECT ServiceAppointment__c FROM ContractorWorkOffer__c
                WHERE Id = :offerId
                LIMIT 1
            ];
            return ContractorExceptionService.createException(
                offerId, offer.ServiceAppointment__c, exceptionType, severity, slaImpact
            );
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static ContractorPerformanceSnapshot__c getContractorPerformance(Id contractorAccountId) {
        try {
            List<ContractorPerformanceSnapshot__c> snapshots = [
                SELECT Id, AcceptanceRate__c, MedianResponseTimeMinutes__c,
                       ScheduleAdherence__c, CSATProxy__c, SnapshotDate__c,
                       TotalOffersInPeriod__c, TotalExceptionsInPeriod__c,
                       CannotCompleteRate__c
                FROM ContractorPerformanceSnapshot__c
                WHERE ContractorAccount__c = :contractorAccountId
                WITH SECURITY_ENFORCED
                ORDER BY SnapshotDate__c DESC
                LIMIT 1
            ];
            return snapshots.isEmpty() ? null : snapshots[0];
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static ContractorWorkOffer__c rerouteOffer(Id offerId, Id newServiceResourceId) {
        try {
            ContractorWorkOffer__c newOffer = ContractorWorkOfferService.rerouteOffer(offerId, newServiceResourceId);
            ContractorWorkOfferService.sendOffer(newOffer.Id);
            return [
                SELECT Id, Name, Status__c, ContractorAccount__r.Name,
                       ProposedServiceResource__r.Name
                FROM ContractorWorkOffer__c
                WHERE Id = :newOffer.Id
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Map<String, Object>> getCandidateContractors(
        Id serviceAppointmentId,
        Id schedulingPolicyId
    ) {
        try {
            return ContractorFSLSchedulingService.getCandidates(serviceAppointmentId, schedulingPolicyId);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static ContractorWorkOffer__c createAndSendOffer(
        Id serviceAppointmentId,
        Id serviceResourceId,
        DateTime respondBy
    ) {
        try {
            // Resolve contractor Account from ServiceResource.AccountId
            ServiceResource sr = [
                SELECT Id, AccountId FROM ServiceResource
                WHERE Id = :serviceResourceId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
            ContractorWorkOffer__c offer = ContractorWorkOfferService.createOffer(
                serviceAppointmentId, sr.AccountId, serviceResourceId, respondBy
            );
            ContractorWorkOfferService.sendOffer(offer.Id);
            return [
                SELECT Id, Name, Status__c, ContractorAccount__r.Name,
                       ProposedServiceResource__r.Name
                FROM ContractorWorkOffer__c
                WHERE Id = :offer.Id
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];
        } catch (ContractorDispatchException e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled
    public static ContractorPerformanceSnapshot__c refreshContractorPerformance(Id contractorAccountId) {
        try {
            Date periodStart = Date.today().addDays(-30);
            Date periodEnd = Date.today();
            return ContractorPerformanceService.generateSnapshot(contractorAccountId, periodStart, periodEnd);
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    @AuraEnabled(cacheable=true)
    public static List<Account> searchContractorAccounts(String searchTerm) {
        try {
            String likeFilter = '%' + String.escapeSingleQuotes(searchTerm) + '%';
            return [
                SELECT Id, Name
                FROM Account
                WHERE Name LIKE :likeFilter
                WITH SECURITY_ENFORCED
                ORDER BY Name
                LIMIT 10
            ];
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }
}
