public with sharing class ContractorReadinessService {

    private static final Integer WEIGHT_SKILLS = 25;
    private static final Integer WEIGHT_CERTS = 20;
    private static final Integer WEIGHT_CAPACITY = 20;
    private static final Integer WEIGHT_PARTS = 20;
    private static final Integer WEIGHT_PERMIT_ACCESS = 15;

    public static ContractorReadinessCheck__c performReadinessCheck(Id offerId) {
        ContractorWorkOffer__c offer = [
            SELECT Id, ServiceAppointment__c, ContractorAccount__c,
                   ProposedServiceResource__c, ProposedStartTime__c, ProposedEndTime__c,
                   ServiceAppointment__r.ParentRecordId
            FROM ContractorWorkOffer__c
            WHERE Id = :offerId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        Id workOrderId = offer.ServiceAppointment__r.ParentRecordId;
        Id resourceId = offer.ProposedServiceResource__c;

        Boolean skillsOk = checkSkills(workOrderId, resourceId);
        Boolean certsOk = checkCertifications(resourceId);
        Boolean capacityOk = checkCapacity(resourceId, offer.ProposedStartTime__c, offer.ProposedEndTime__c);
        Boolean partsOk = checkParts(workOrderId);
        Boolean permitOk = checkPermitDocuments(workOrderId);
        Boolean accessOk = checkAccessInstructions(workOrderId);

        Integer score = 0;
        score += skillsOk ? WEIGHT_SKILLS : 0;
        score += certsOk ? WEIGHT_CERTS : 0;
        score += capacityOk ? WEIGHT_CAPACITY : 0;
        score += partsOk ? WEIGHT_PARTS : 0;
        Integer permitAccessScore = 0;
        if (permitOk && accessOk) {
            permitAccessScore = WEIGHT_PERMIT_ACCESS;
        } else if (permitOk || accessOk) {
            permitAccessScore = WEIGHT_PERMIT_ACCESS / 2;
        }
        score += permitAccessScore;

        String riskLevel = calculateRiskLevel(score);

        List<String> details = new List<String>();
        details.add('Skills: ' + (skillsOk ? 'PASS' : 'FAIL'));
        details.add('Certifications: ' + (certsOk ? 'PASS' : 'FAIL'));
        details.add('Capacity: ' + (capacityOk ? 'PASS' : 'FAIL'));
        details.add('Parts: ' + (partsOk ? 'PASS' : 'FAIL'));
        details.add('Permits: ' + (permitOk ? 'PASS' : 'FAIL'));
        details.add('Access: ' + (accessOk ? 'PASS' : 'FAIL'));

        ContractorReadinessCheck__c check = new ContractorReadinessCheck__c(
            ContractorWorkOffer__c = offerId,
            SkillsOk__c = skillsOk,
            CertificationsOk__c = certsOk,
            CapacityOk__c = capacityOk,
            PartsOk__c = partsOk,
            PermitOk__c = permitOk,
            AccessOk__c = accessOk,
            OverallScore__c = score,
            CheckPerformedAt__c = DateTime.now(),
            CheckDetails__c = String.join(details, '\n')
        );
        insert check;

        ContractorWorkOffer__c offerUpdate = new ContractorWorkOffer__c(
            Id = offerId,
            ReadinessScore__c = score,
            RiskLevel__c = riskLevel
        );
        update offerUpdate;

        return check;
    }

    private static Boolean checkSkills(Id workOrderId, Id resourceId) {
        if (resourceId == null || workOrderId == null) {
            return false;
        }

        List<WorkOrder> workOrders = [
            SELECT WorkTypeId FROM WorkOrder
            WHERE Id = :workOrderId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        if (workOrders.isEmpty() || workOrders[0].WorkTypeId == null) {
            return true;
        }

        Set<Id> requiredSkillIds = new Set<Id>();
        for (SkillRequirement sr : [
            SELECT SkillId FROM SkillRequirement
            WHERE RelatedRecordId = :workOrders[0].WorkTypeId
            WITH SECURITY_ENFORCED
        ]) {
            requiredSkillIds.add(sr.SkillId);
        }

        if (requiredSkillIds.isEmpty()) {
            return true;
        }

        Set<Id> resourceSkillIds = new Set<Id>();
        for (ServiceResourceSkill srs : [
            SELECT SkillId FROM ServiceResourceSkill
            WHERE ServiceResourceId = :resourceId
            AND (EffectiveStartDate = NULL OR EffectiveStartDate <= TODAY)
            AND (EffectiveEndDate = NULL OR EffectiveEndDate >= TODAY)
            WITH SECURITY_ENFORCED
        ]) {
            resourceSkillIds.add(srs.SkillId);
        }

        return resourceSkillIds.containsAll(requiredSkillIds);
    }

    private static Boolean checkCertifications(Id resourceId) {
        if (resourceId == null) {
            return false;
        }

        List<ServiceResourceSkill> expiringSkills = [
            SELECT Id FROM ServiceResourceSkill
            WHERE ServiceResourceId = :resourceId
            AND EffectiveEndDate != NULL
            AND EffectiveEndDate < :Date.today().addDays(30)
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        return expiringSkills.isEmpty();
    }

    private static Boolean checkCapacity(Id resourceId, DateTime proposedStart, DateTime proposedEnd) {
        if (resourceId == null) {
            return false;
        }
        if (proposedStart == null || proposedEnd == null) {
            return true;
        }

        List<ResourceAbsence> absences = [
            SELECT Id FROM ResourceAbsence
            WHERE ResourceId = :resourceId
            AND Start <= :proposedEnd
            AND End >= :proposedStart
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        return absences.isEmpty();
    }

    private static Boolean checkParts(Id workOrderId) {
        if (workOrderId == null) {
            return true;
        }

        List<ProductRequired> requiredProducts = [
            SELECT Id FROM ProductRequired
            WHERE ParentRecordId = :workOrderId
            WITH SECURITY_ENFORCED
        ];

        if (requiredProducts.isEmpty()) {
            return true;
        }

        List<ProductRequestLineItem> pendingRequests = [
            SELECT Id FROM ProductRequestLineItem
            WHERE ParentId IN (
                SELECT Id FROM ProductRequest WHERE WorkOrderId = :workOrderId
            )
            AND Status != 'Received'
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        return pendingRequests.isEmpty();
    }

    private static Boolean checkPermitDocuments(Id workOrderId) {
        if (workOrderId == null) {
            return true;
        }

        List<ContentDocumentLink> docs = [
            SELECT Id FROM ContentDocumentLink
            WHERE LinkedEntityId = :workOrderId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        return !docs.isEmpty();
    }

    private static Boolean checkAccessInstructions(Id workOrderId) {
        if (workOrderId == null) {
            return true;
        }

        List<WorkOrder> wos = [
            SELECT Id, Description FROM WorkOrder
            WHERE Id = :workOrderId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];

        return !wos.isEmpty() && String.isNotBlank(wos[0].Description);
    }

    private static String calculateRiskLevel(Integer score) {
        if (score >= 80) return 'Low';
        if (score >= 60) return 'Medium';
        if (score >= 40) return 'High';
        return 'Critical';
    }

}
