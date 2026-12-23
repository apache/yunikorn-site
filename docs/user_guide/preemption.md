---
id: preemption_cases
title: Preemption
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

Preemption is an essential feature found in most schedulers, and it plays a crucial role in enabling key system functionalities like DaemonSets in K8s, as well as SLA and prioritization-based features.

This document provides a brief introduction to the concepts and configuration methods of preemption in YuniKorn. For a more comprehensive understanding of YuniKorn's design and practical ideas related to preemption, please refer to the [design document](design/preemption.md).

## Kubernetes Preemption

Preemption in Kubernetes operates based on priorities. Starting from Kubernetes 1.14, you can configure preemption by adding a `preemptionPolicy` to the `PriorityClass`. However, it is important to note that preemption in Kubernetes is solely based on the priority of the pod during scheduling. The full documentation can be found [here](https://kubernetes.io/docs/concepts/scheduling-eviction/pod-priority-preemption/#preemption).

While Kubernetes does support preemption, it does have some limitations. Preemption settings in Kubernetes only define if preemption of other pods may occur during the scheduling cycle to schedule the pod. The setting does not define what can happen to the pod itself once the scheduling is complete. However, when considering batch or data processing workloads, it becomes necessary to account for the possibility of opting out at runtime.

## YuniKorn Preemption

In YuniKorn, we offer two preemption types: general and DaemonSet. DaemonSet preemption is much more straightforward, as it ensures that pods which must run on a particular node are allowed to do so. When choosing which running pods to remove on that node, YuniKorn first accounts for space that is already free, skips pods that do not help free the needed resources, sorts remaining pods based on what the DaemonSet pod needs, and checks Kubernetes scheduling rules (such as pod affinity and anti-affinity). The rest of the documentation only concerns generic preemption. For a comprehensive explanation of DaemonSet preemption, please consult the [design document](design/simple_preemptor.md).

YuniKorn's generic preemption is based on a hierarchical queue model, enabling pods to opt out of running. Preemption is triggered after a specified delay, ensuring that each queue's resource usage reaches at least the guaranteed amount of resources. To configure the delay time for preemption triggering, you can utilize the `preemption.delay` property in the configuration.

To prevent the occurrence of preemption storms or loops, where subsequent preemption tasks trigger additional preemption tasks, we have designed seven preemption laws. These laws are as follows:

1. Preemption policies are strong suggestions, not guarantees
2. Preemption can never leave a queue lower than its guaranteed capacity
3. A task cannot preempt other tasks in the same application
4. A task cannot trigger preemption unless its queue is under its guaranteed capacity
5. A task cannot be preempted unless its queue is over its guaranteed capacity
6. A task can only preempt a task with lower or equal priority
7. A task cannot preempt tasks outside its preemption fence

For a detailed explanation of these preemption laws, please refer to the preemption [design document](design/preemption.md#the-laws-of-preemption).

Next, we will provide a few examples to help you understand the functionality and impact of preemption, allowing you to deploy it effectively in your environment. You can find the necessary files for the examples in the yunikorn-k8shim/deployments/examples/preemption directory.

Included in the files is a YuniKorn configuration that defines the queue configuration as follows:

```bash
queues.yaml: |
    partitions: 
    - name: default
      placementrules:
        - name: provided
          create: true
      queues:
        - name: root
          submitacl: '*'
          properties:
            preemption.policy: fence
            preemption.delay: 10s
          queues:
          - name: 1-normal ...
          - name: 2-no-guaranteed ...
          - name: 3-priority-class ...
          - name: 4-priority-queue ...
          - name: 5-fence ...
```

Each queue corresponds to a different example, and the preemption will be triggered 10 seconds after deployment, as indicated in the configuration `preemption.delay: 10s`.

### General Preemption Case

In this case, we will demonstrate the outcome of triggering preemption when the queue resources are distributed unevenly in a general scenario.

We will deploy 10 pods with a resource requirement of 1 to both `queue-1` and `queue-2`. First, we deploy to `queue-1` and then introduce a few seconds delay before deploying to `queue-2`. This ensures that the resource usage in `queue-1` will exceed that of `queue-2`, depleting all resources in the parent queue and triggering preemption.

| Queue            | Max Resource | Guaranteed Resource |
| ---------------- | ------------ | ------------------- |
| `normal`         | 12           | - (not configured)  |
| `normal.queue-1` | 10           | 5                   |
| `normal.queue-2` | 10           | 5                   |

Result:

When a set of guaranteed resources is defined, preemption aims to ensure that all queues satisfy their guaranteed resources. Preemption stops once the guaranteed resources are met (law 4). A queue may be preempted if it has more resources than its guaranteed amount. For instance, in this case, if queue-1 has fewer resources than its guaranteed amount (\<5), it will not be preempted (law 5).

| Queue            | Resource before preemption | Resource after preemption |
| ---------------- | -------------------------- | ------------------------- |
| `normal.queue-1` | 10 (victim)                | 7                         |
| `normal.queue-2` | 2                          | 5 (guaranteed minimum)    |

![preemption_normal_case](../assets/preemption_normal_case.png)

### Priority

In general, a pod can preempt a pod with equal or lower priority. You can set the priority by defining a [PriorityClass](https://kubernetes.io/docs/concepts/scheduling-eviction/pod-priority-preemption/) or by utilizing [queue priorities](priorities).

While preemption allows service-type pods to scale up or down through preemption, it can also lead to the preemption of pods that should not be preempted in certain scenarios:

1. Spark Jobs, where the driver pod manages a large number of jobs, and if preempted, all jobs will be affected.
2. Interactive pods, such as Python notebooks, have a significant impact when restarted and should be avoided from preemption.

To address this issue, we have designed a "do not preempt me" flag. You can set the annotation `yunikorn.apache.org/allow-preemption` to `false` in the PriorityClass to prevent pod requests from being preempted. 
> **_NOTE:_** The flag `yunikorn.apache.org/allow-preemption` is a request only. It is not guaranteed but Pods annotated with this flag will be preempted after regular Pods.

### Victim Order

When choosing victims, YuniKorn splits the running Pods into three types and tries them in this order: **Regular > Opted-out > Originator**.

| Order | Type       | Description                                                      |
| ----- | ---------- | ---------------------------------------------------------------- |
| 1     | Regular    | Pods that allow preemption (the default).                        |
| 2     | Opted-out  | Pods with `yunikorn.apache.org/allow-preemption` set to `false`. |
| 3     | Originator | The Pod that started the application, such as a Spark driver.    |

Originator Pods are preempted last, after opted-out Pods, because preempting the originator usually fails the whole application. The same order is used by generic, DaemonSet and quota preemption.

### How YuniKorn Selects Victims for a Pending Pod

Starting in YuniKorn 1.11, victim selection and filtering are evaluated from the perspective of the pending Pod (often called an *ask* in YuniKorn). This reduces unnecessary preemptions and avoids cases where larger Pods fail to preempt enough room.

- **Only requested resources are considered:** When checking whether the pending Pod's queue is below its guaranteed quota, or whether another queue is above its guaranteed quota, YuniKorn only looks at the resource types the pending Pod actually requests. For example, if a pending Pod only requests CPU, a shortfall or negative value in GPU on either queue does not affect the decision. In addition, if neither the pending Pod's queue nor any of its parent queues defines a guaranteed quota, that Pod will not trigger preemption.
- **Counting free space on each node:** When YuniKorn checks a node to see if the pending Pod can run there by preempting running Pods, it first counts the free resources already available on that node. It then tracks how many resources are still missing (the *shortfall*) and selects victim Pods until the missing amount is covered, while also accounting for Kubernetes scheduling rules such as pod anti-affinity. When multiple nodes can host the pending Pod, YuniKorn compares them using the cost of the actual Pods it would preempt on each node (for example, preferring a node that avoids preempting `Originator` or `Opted-out` Pods) and picks the best node.
- **Selecting extra victims for queue headroom:** If a node already has enough free capacity for the pending Pod but the pending Pod's queue still lacks guaranteed quota headroom, YuniKorn can select additional victims on other nodes.
- **Protecting guaranteed quota on victim queues:** Before picking a running Pod as a victim, YuniKorn checks two things:
  1. The victim queue must currently be above its guaranteed quota for at least one resource type that the pending Pod requests, and preempting that Pod must free some of that resource.
  2. Removing that Pod will not push the victim queue—or its parent queues—below their guaranteed quota for any resource that is currently at or above guaranteed.

  If the pending Pod's queue defines its own guaranteed quota, shared parent queues above both queues are excluded from this check so one sibling queue can still preempt another without being blocked.
- **Sorting victims based on the pending Pod:** Within each tier of the victim order (`Regular`, `Opted-out`, and `Originator`), YuniKorn sorts eligible Pods in the following order:
  1. **Resource types in common:** Pods that use more of the same resource types requested by the pending Pod are tried first (for example, if the pending Pod needs both CPU and GPU, a Pod using both is preferred over one using only CPU).
  2. **Priority:** Lower-priority Pods are tried first.
  3. **Creation time:** Newer Pods are tried first (grouped by the hour), so longer-running Pods are preserved when possible.
  4. **Resource share:** Considering only the resource types requested by the pending Pod, Pods using a smaller share are tried first.
  5. **Unique identifier:** If all criteria above tie, YuniKorn uses each Pod's unique identifier (its allocation key) to keep the order consistent.


### PriorityClass

In this example, we will demonstrate the configuration of `yunikorn.apache.org/allow-preemption` using PriorityClass and observe its effect. The default value for this configuration is set to `true`.

```bash
apiVersion: scheduling.k8s.io/v1
kind: PriorityClass
metadata:
  name: preemption-not-allow
  annotations:
    "yunikorn.apache.org/allow-preemption": "false"
value: 0
```

We will deploy 8 pods with a resource requirement of 1 to `queue-1`, `queue-2`, and `queue-3`, respectively. We will deploy to `queue-1` and `queue-2` first, followed by a few seconds delay before deploying to `queue-3`. This ensures that the resource usage in `queue-1` and `queue-2` will be greater than that in `queue-3`, depleting all resources in the parent queue and triggering preemption.

| Queue        | Max Resource | Guaranteed Resource | `allow-preemption` |
| ------------ | ------------ | ------------------- | ------------------ |
| `rt`         | 16           | -                   |                    |
| `rt.queue-1` | 8            | 3                   | `true`             |
| `rt.queue-2` | 8            | 3                   | `false`            |
| `rt.queue-3` | 8            | 3                   | `true`             |

Result:

When preemption is triggered, `queue-3` will start searching for a victim. However, since `queue-2` is set with allow-preemption as false, the resources of `queue-1` will be preempted.

Please note that setting `yunikorn.apache.org/allow-preemption` is a strong recommendation but does not guarantee the lack of preemption. When this flag is set to `false`, it moves the Pod behind regular Pods in the preemption list, giving it a lower priority for preemption compared to regular Pods. However, in certain scenarios, such as when no other preemption options are available, Pods with this flag may still be preempted.

For example, even with `allow-preemption` set to `false`, DaemonSet pods can still trigger preemption. Additionally, if an application in `queue-1` has a higher priority than one in `queue-3`, the application in `queue-2` will be preempted because an application can never preempt another application with a higher priority. In such cases where no other preemption options exist, the `allow-preemption` flag may not prevent preemption.


| Queue        | Resource before preemption | Resource after preemption |
| ------------ | -------------------------- | ------------------------- |
| `rt.queue-1` | 8 (victim)                 | 5                         |
| `rt.queue-2` | 8                          | 8                         |
| `rt.queue-3` | 0                          | 3 (guaranteed minimum)    |

![preemption_priorityclass_case](../assets/preemption_priorityclass_case.png)

### Priority Queue

In addition to utilizing the default PriorityClass in Kubernetes, you can configure priorities directly on a [YuniKorn queue](priorities).

In the following example, we will demonstrate preemption based on queue priority.

We will deploy five pods with a resource demand of 3 in the `high-pri` queue, `norm-pri` queue, and `low-pri` queue, respectively. We will deploy them to the `norm-pri` queue first, ensuring that the resources in the `root`(parent queue) will be fully utilized. This will result in uneven resource distribution among the queues, triggering preemption.

| Queue           | Max Resource | Guaranteed Resource | priority.offset |
| --------------- | ------------ | ------------------- | --------------- |
| `root`          | 18           | -                   |                 |
| `root.high-pri` | 10           | 6                   | 100             |
| `root.norm-pri` | 18           | 6                   | 0               |
| `root.low-pri`  | 10           | 6                   | -100            |

Result:

A queue with higher priority can preempt resources from a queue with lower priority, and preemption stops when the queue has preempted enough resources to satisfy its guaranteed resources.

| Queue           | Resource before preemption | Resource after preemption |
| --------------- | -------------------------- | ------------------------- |
| `root.high-pri` | 0                          | 6 (guaranteed minimum)    |
| `root.norm-pri` | 18 (victim)                | 12                        |
| `root.low-pri`  | 0                          | 0                         |

![preemption_priority_queue_case](../assets/preemption_priority_queue_case.png)

### Preemption Fence

In a multi-tenant environment, it is essential to prevent one tenant from occupying the resources of another tenant. In YuniKorn, we map tenants to a queue hierarchy, the queue hierarchy can thus cross tenant boundaries.

To address this issue, YuniKorn introduces a [preemption fence](design/preemption.md#preemption-fence), which is a setting on the queue that prevents preemption from looking at queues outside the fence boundary.  The fence is a one-way fence. It prevents going out (i.e. higher up the queue hierarchy), but does not prevent coming in (or down) the queue hierarchy.

```bash
...
queues:
- name: default
  properties:
    preemption.policy: fence
```

We will use the following diagram as an example:

![preemption_fence_hierarchy_case](../assets/preemption_fence_hierarchy_case.png)

In this example, we will sequentially deploy 15 pods with a resource requirement of 1 to each sub-queue.

First, we deploy `queue-1` in `tenant-a` and wait until the application in `queue-1` occupies all the resources of `tenant-a`. Then, we deploy `queue-2` after the resources of `tenant-a` are fully utilized. Next, we deploy the application `ten-b.queue-3` and allocate resources to the system when the fence queue is full.

| Queue              | Max Resource | Guaranteed Resource | fence |
| ------------------ | ------------ | ------------------- | ----- |
| `rt`               | 3            | -                   | true  |
| `rt.ten-a`         | 15           | 5                   | true  |
| `rt.ten-a.queue-1` | 15           | 2                   |       |
| `rt.ten-a.queue-2` | 15           | 2                   | true  |
| `rt.ten-b`         | 15           | 10                  | true  |
| `rt.ten-b.queue-3` | 15           | 10                  |       |
| `rt.sys`           | 15           | 10                  |       |

Result:

In this example, two imbalances are observed:

- Within `ten-a`, `queue-1` occupies all the resources, while `queue-2` has no resources. However, since `queue-2` is configured with a fence, it cannot acquire resources from outside the fence.
  ![preemption_fence_case1](../assets/preemption_fence_case1.png)
- Inside the `rt` queue, both `ten-a` and `ten-b` occupy all the resources, while the `sys` queue has no resources, and no fence is set up. Therefore, the `sys` queue can acquire resources from the queues in the hierarchy until its guaranteed resources are met. In this case, the `sys` queue acquires resources from both `ten-a` and `ten-b`.
  ![preemption_fence_case2](../assets/preemption_fence_case2.png)

| Queue              | Resource before preemption | Resource after preemption |
| ------------------ | -------------------------- | ------------------------- |
| `rt.ten-a`         | 15                         | 10                        |
| `rt.ten-a.queue-1` | 15                         | 10                        |
| `rt.ten-a.queue-2` | 0                          | 0                         |
| `rt.ten-b`         | 15                         | 10                        |
| `rt.ten-b.queue-3` | 15                         | 10                        |
| `rt.sys`           | 0                          | 10                        |

### Redistribution of Quota and Preemption Storm

#### Redistribution of Quota

Setting up guaranteed resources for the queue present at a higher level in the queue hierarchy helps to re-distribute the quota among different groups. Especially when workloads of the same priority run in different groups, unlike the default scheduler, YuniKorn preempts workloads of the same priority to free up resources for pending workloads who deserve to get the resources as per the queues guaranteed quota. At times, one needs this kind of queue setup in a real production cluster for redistribution.

For example, root.region[1-N].country[1-N].state[1-N]

![preemption_quota_redistribution](../assets/preemption_quota_redistribution.png)

This queue setup has N regions under “root”, each region has N countries. If administrators want to redistribute the workloads of the same priority among different regions, then it is better to define the guaranteed quota for each region so that preemption helps to reach the situation of running the workloads by redistribution based on the guaranteed quota each region is supposed to get. That way each region uses the resources it deserves to get at the maximum possible level from the overall cluster resources.

#### Preemption Storm

With a setup like above, there is a side effect of increasing the chance of a preemption storm or loop happening within the specific region between different state queues (siblings belonging to same parent).

ReplicaSets are a good example to look at for looping and circular preemption. Each time a pod from a replica set is removed the ReplicaSet controller will create a new pod to make sure the set is complete. That auto-recreation could trigger loops as described below.

![preemption_storm](../assets/preemption_storm.png)

State of the queues:

#### `Region1`

* Guaranteed: vcores = 10
* Usage: vcores = 8
* Under guaranteed: usage < guaranteed, starving

#### `State1`

* Guaranteed: nil
* A ReplicaSet is submitted to queue and requesting 9 replicas, with each replica requiring `{vcores: 1}`.
* 4 replicas are running. Usage: vcores = 4
* 5 replicas are waiting for resources. Pending: vcores = 5
* Inherits "under guaranteed" behaviour from `Region1`, eligible to trigger preemption

#### `State2`

* Guaranteed: nil
* A ReplicaSet is submitted to queue and requesting 9 replicas, with each replica requiring `{vcores: 1}`.
* 4 replicas are running. Usage: vcores = 4
* 5 replicas are waiting for resources. Pending: vcores = 5
* Inherits "under guaranteed" behaviour from `Region1`, eligible to trigger preemption

Replica set `State1 Repl` runs in queue `State1`. Replica set `State2 Repl` runs in the queue `State2`. Both queues belong to the same parent queue (they are siblings), `Country1`. The pods all run with the same settings for priority and preemption. There is no space left on the cluster. Both region, `Region1` and country, `Country1` queue usage is `{vcores:8}`. Since `Region1` has a guaranteed quota of `{vcores:10}` and usage of `{vcores:8}` lower than its guaranteed quota leading to starvation of resources. All the queues (including both direct or indirect) below the parent queue are starving as it inherits the “under guaranteed” behavior from above said parent queue, `Region1` calculation unless each state (leaf) queue has its own guaranteed quota. Now, either one of these state queues can trigger preemption. 

Let's say, `state1` triggers preemption to meet resource requirements for pending pods.
To make room for a `State1 Repl` pod, a pod from the `State2 Repl` set is preempted. Now, the pending `State1 Repl` pod moves from pending to running. Now, the next scheduling cycle comes. Let's say, `State2` triggers preemption to meet resource requirements for its pending pods. In addition to already existing pending pods, pod preempted (killed) in earlier scheduling cycles would have been recreated automatically by this time as it is a replica set. To make room for a `State2 Repl` pod, a pod from the `State1 Repl` set is preempted. Now, the pending `State2 Repl` pod moves from pending to running and preempted (killed) pod belonging to `State1 Repl` set would be recreated again. Now, the next scheduling cycle comes. Again, the whole loop repeats killing each other from the siblings without going anywhere leading to a preemption storm causing instability of the queues. It could even happen for a child queue below `Country2` that gets caught in the preemption storm.

Defining guaranteed resources at queues at lower level or at end leaf queues can avoid the preemption storm or loop from happening in the cluster. Administrators should be aware of the side effects of setting up guaranteed resources at any specific location in the queue hierarchy to reap the best possible outcomes of the preemption process.

## Foreign Pod Inclusion

[Foreign pod tracking](design/foreign_pod_tracking.md) replaced simple usage only tracking for all non YuniKorn pods on a node in YuniKorn 1.7.0.
Preemption victim selection until YuniKorn 1.11 was based purely on the pods that were scheduled by YuniKorn.
YuniKorn now considers all pods, foreign or YuniKorn scheduled, during the victim selection process for general and DaemonSet preemption.
The inclusion of foreign pods in the victim list makes it possible to consider a wider set of nodes. It also could prevent higher priority pods scheduled by YuniKorn from being preempted while leaving low priority pods from other schedulers running.
Leaving low priority pods from other schedulers running is difficult to defend when preemption is defined to be priority based.

### Static pods
Static pods are a special pod type that cannot be preempted. A static pod is managed directly by the kubelet daemon on a specific node. A mirror pod for each static pod exists in the API server. These pods will never be preempted.

### DaemonSet pods
Pods created and managed as part of a DaemonSet must run on the specific node, i.e. the `requiredNode` value tracked in YuniKorn. Preempting a DaemonSet managed pod will only result in the recreation of the pod which could trigger further preemption cycles. These foreign pods are not considered during preemption.

### Victim Selection Inclusion
Preemption adds foreign pods while building the victim list separately from YuniKorn pods as they are not linked to queues. Foreign pod victims have no impact on the queue usage and cannot be excluded because a queue goes below its guaranteed resources.
foreign pod is considered only if the priority of the pod is **strictly** lower than the pod triggering preemption. Equal priority foreign pods are not added to the victim list, contrary to the YuniKorn pod selections.
All pods, foreign and YuniKorn, that have been added to the victim list are sorted based on the same criteria. Foreign pods are always considered regular pods as defined in the [victim order](#victim-order).  

