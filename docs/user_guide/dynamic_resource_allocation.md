---
id: dynamic_resource_allocation
title: Dynamic Resource Allocation
description: YuniKorn 1.11.0 does not support scheduling with Dynamic Resource Allocation yet.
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

YuniKorn 1.11.0 does not support scheduling with Kubernetes [Dynamic Resource Allocation](https://kubernetes.io/docs/concepts/resource-management/dynamic-resource-allocation/) (DRA) yet.
This release only adds the plumbing for DRA to the Kubernetes shim, so do not expect scheduling based on DRA to work.
Support is planned for 1.12.0 and tracked in [YUNIKORN-3678](https://issues.apache.org/jira/browse/YUNIKORN-3678).
