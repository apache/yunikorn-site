---
id: dynamic_resource_allocation
title: Dynamic Resource Allocation support
description: Dynamic Resource Allocation support
keywords:
 - DRA
 - dynamic resource allocation
 - ResourceClaim
---

<!--
Licensed to the Apache Software Foundation (ASF) under one
or more contributor license agreements.  See the NOTICE file
distributed with this work for additional information
regarding copyright ownership.  The ASF licenses this file
to you under the Apache License, Version 2.0 (the
"License"); you may not use this file except in compliance
with the License.  You may obtain a copy of the License at

  http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing,
software distributed under the License is distributed on an
"AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
KIND, either express or implied.  See the License for the
specific language governing permissions and limitations
under the License.
-->

# Dynamic Resource Allocation support

## YuniKorn 1.11 DRA Support Phase 1

The K8shim has been updated to include [DRA](https://kubernetes.io/docs/concepts/resource-management/dynamic-resource-allocation/) support. This support adds new informers for DRA related objects. New plugins are added to support DRA decisions. The helm chart provided RBAC for the scheduler has been updated to include the new permission for the DRA informers.

This is **NOT** a full integration into the scheduling cycle yet. Pods that specify DRA resources will not cause crashes of the scheduler. However, there is no guarantee that they are scheduled correctly, and they may have side effects on the overall scheduling cycle. The recommendation is to **NOT** use DRA resources until full support is added in the upcoming release.

Full support is planned for 1.12.0 and tracked in [YUNIKORN-3678](https://issues.apache.org/jira/browse/YUNIKORN-3678).
