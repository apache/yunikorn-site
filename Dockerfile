# Licensed to the Apache Software Foundation (ASF) under one or more
# contributor license agreements.  See the NOTICE file distributed with
# this work for additional information regarding copyright ownership.
# The ASF licenses this file to You under the Apache License, Version 2.0
# (the "License"); you may not use this file except in compliance with
# the License.  You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

ARG NODE_VERSION=24.24.0
FROM node:${NODE_VERSION}

WORKDIR /yunikorn-site
ARG PNPM_VERSION
RUN npm install -g pnpm@${PNPM_VERSION}
COPY pnpm-lock.yaml /yunikorn-site
RUN pnpm fetch

COPY . /yunikorn-site
RUN pnpm install -r --prefer-offline
RUN pnpm build
ENTRYPOINT [ "pnpm","start","--host","0.0.0.0" ]
