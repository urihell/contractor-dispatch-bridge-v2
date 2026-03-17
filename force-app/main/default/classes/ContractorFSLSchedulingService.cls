public without sharing class ContractorFSLSchedulingService {

    /**
     * Gets candidate resources for a Service Appointment using the FSL scheduling engine.
     * Uses GradeSlotsService to return resources graded by the scheduling policy,
     * sorted by best grade descending.
     */
    public static List<Map<String, Object>> getCandidates(Id serviceAppointmentId, Id schedulingPolicyId) {
        ServiceAppointment sa = [
            SELECT ServiceTerritoryId, ParentRecordId, EarliestStartTime, DueDate
            FROM ServiceAppointment
            WHERE Id = :serviceAppointmentId LIMIT 1
        ];

        // Resolve required skills from the Work Order's Work Type
        Set<Id> requiredSkillIds = getRequiredSkillIds(sa.ParentRecordId);

        // Get all active contractor resources in the SA's territory
        Set<Id> contractorIdsInTerritory = new Set<Id>();
        Map<Id, ServiceResource> contractorMap = new Map<Id, ServiceResource>();
        if (sa.ServiceTerritoryId != null) {
            for (ServiceResource sr : [
                SELECT Id, Name FROM ServiceResource
                WHERE IsActive = true
                AND Is_Contractor__c = true
                AND Id IN (SELECT ServiceResourceId FROM ServiceTerritoryMember
                           WHERE ServiceTerritoryId = :sa.ServiceTerritoryId)
                ORDER BY Name
            ]) {
                contractorIdsInTerritory.add(sr.Id);
                contractorMap.put(sr.Id, sr);
            }
        }

        // Filter by skills: only keep contractors that have ALL required skills
        Set<Id> qualifiedContractorIds;
        if (requiredSkillIds.isEmpty()) {
            qualifiedContractorIds = contractorIdsInTerritory;
        } else {
            qualifiedContractorIds = filterBySkills(contractorIdsInTerritory, requiredSkillIds);
        }

        // Run FSL grading to get grades/slots for qualified contractors
        List<Map<String, Object>> candidates = new List<Map<String, Object>>();

        if (schedulingPolicyId == null) {
            List<FSL__Scheduling_Policy__c> policies = [
                SELECT Id FROM FSL__Scheduling_Policy__c ORDER BY Name LIMIT 1
            ];
            if (!policies.isEmpty()) {
                schedulingPolicyId = policies[0].Id;
            }
        }

        Set<Id> gradedIds = new Set<Id>();
        if (schedulingPolicyId != null) {
            FSL.GradeSlotsService gss = new FSL.GradeSlotsService(schedulingPolicyId, serviceAppointmentId);
            FSL.AdvancedGapMatrix matrix = gss.GetGradedMatrix(true);

            if (matrix.ResourceIDToScheduleData != null) {
                for (Id resourceId : matrix.ResourceIDToScheduleData.keySet()) {
                    if (!qualifiedContractorIds.contains(resourceId)) {
                        continue;
                    }
                    gradedIds.add(resourceId);
                    FSL.ResourceScheduleData rsd = matrix.ResourceIDToScheduleData.get(resourceId);
                    ServiceResource sr = rsd.Resource?.getResource();

                    Map<String, Object> candidate = new Map<String, Object>();
                    candidate.put('serviceResourceId', resourceId);
                    candidate.put('serviceResourceName', sr?.Name);
                    candidate.put('isContractor', true);

                    if (rsd.SchedulingOptions != null && !rsd.SchedulingOptions.isEmpty()) {
                        FSL.SchedulingOption bestOption = rsd.SchedulingOptions[0];
                        candidate.put('grade', bestOption.Grade.round());
                        candidate.put('startTime', bestOption.Interval?.Start);
                        candidate.put('endTime', bestOption.Interval?.Finish);
                        candidate.put('slotCount', rsd.SchedulingOptions.size());
                    } else {
                        // FSL graded this resource but found no available slots — skip
                        continue;
                    }

                    candidates.add(candidate);
                }
            }
        }

        // Add qualified contractors that FSL didn't grade (e.g. community users)
        // but only if they have no absences overlapping the SA window
        Set<Id> ungradedIds = new Set<Id>();
        for (Id contractorId : qualifiedContractorIds) {
            if (!gradedIds.contains(contractorId)) {
                ungradedIds.add(contractorId);
            }
        }

        if (!ungradedIds.isEmpty() && sa.EarliestStartTime != null && sa.DueDate != null) {
            Set<Id> unavailableIds = new Set<Id>();
            for (ResourceAbsence ra : [
                SELECT ResourceId FROM ResourceAbsence
                WHERE ResourceId IN :ungradedIds
                AND Start <= :sa.DueDate
                AND End >= :sa.EarliestStartTime
            ]) {
                unavailableIds.add(ra.ResourceId);
            }
            ungradedIds.removeAll(unavailableIds);
        }

        for (Id contractorId : ungradedIds) {
            ServiceResource sr = contractorMap.get(contractorId);
            Map<String, Object> candidate = new Map<String, Object>();
            candidate.put('serviceResourceId', sr.Id);
            candidate.put('serviceResourceName', sr.Name);
            candidate.put('isContractor', true);
            candidate.put('grade', 0);
            candidate.put('slotCount', 0);
            candidates.add(candidate);
        }

        candidates.sort(new GradeComparator());
        return candidates;
    }

    private static Set<Id> getRequiredSkillIds(Id workOrderId) {
        Set<Id> skillIds = new Set<Id>();
        if (workOrderId == null) {
            return skillIds;
        }
        List<WorkOrder> workOrders = [
            SELECT WorkTypeId FROM WorkOrder WHERE Id = :workOrderId LIMIT 1
        ];
        if (workOrders.isEmpty() || workOrders[0].WorkTypeId == null) {
            return skillIds;
        }
        for (SkillRequirement sr : [
            SELECT SkillId FROM SkillRequirement
            WHERE RelatedRecordId = :workOrders[0].WorkTypeId
        ]) {
            skillIds.add(sr.SkillId);
        }
        return skillIds;
    }

    private static Set<Id> filterBySkills(Set<Id> resourceIds, Set<Id> requiredSkillIds) {
        Set<Id> qualified = new Set<Id>();
        if (resourceIds.isEmpty()) {
            return qualified;
        }
        // Build a map of resourceId -> set of active skill Ids
        Map<Id, Set<Id>> resourceSkillMap = new Map<Id, Set<Id>>();
        for (Id resId : resourceIds) {
            resourceSkillMap.put(resId, new Set<Id>());
        }
        for (ServiceResourceSkill srs : [
            SELECT ServiceResourceId, SkillId FROM ServiceResourceSkill
            WHERE ServiceResourceId IN :resourceIds
            AND (EffectiveStartDate = NULL OR EffectiveStartDate <= TODAY)
            AND (EffectiveEndDate = NULL OR EffectiveEndDate >= TODAY)
        ]) {
            if (resourceSkillMap.containsKey(srs.ServiceResourceId)) {
                resourceSkillMap.get(srs.ServiceResourceId).add(srs.SkillId);
            }
        }
        for (Id resId : resourceSkillMap.keySet()) {
            if (resourceSkillMap.get(resId).containsAll(requiredSkillIds)) {
                qualified.add(resId);
            }
        }
        return qualified;
    }

    private class GradeComparator implements Comparator<Map<String, Object>> {
        public Integer compare(Map<String, Object> a, Map<String, Object> b) {
            Decimal gradeA = (Decimal) a.get('grade');
            Decimal gradeB = (Decimal) b.get('grade');
            if (gradeB > gradeA) return 1;
            if (gradeB < gradeA) return -1;
            return 0;
        }
    }
}
