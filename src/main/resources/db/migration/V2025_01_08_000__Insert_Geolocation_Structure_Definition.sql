-- V2025_01_08_000__Insert_Geolocation_Structure_Definition.sql
CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RESOURCE START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RESOURCE', (SELECT MAX(RES_ID) FROM HFJ_RESOURCE));

CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RES_VER START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RES_VER', (SELECT MAX(PID) FROM HFJ_RES_VER));

INSERT INTO public.hfj_resource
(res_id, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, fhir_id, sp_has_links, hash_sha256, sp_index_status, res_language, sp_cmpstr_uniq_present, sp_cmptoks_present, sp_coords_present, sp_date_present, sp_number_present, sp_quantity_nrml_present, sp_quantity_present, sp_string_present, sp_token_present, sp_uri_present, res_type, search_url_present, res_ver)
VALUES(nextval('SEQ_HFJ_RESOURCE'), NULL, NULL, NULL, 'R4', false, now(), now(), currval('SEQ_HFJ_RESOURCE'), true, NULL, 1, NULL, false, false, false, false, false, false, false, true, true, true, 'StructureDefinition', false, 1);

-- The reference to this structure definition is validated against the official FHIR document available at the following link:https://hl7.org/fhir/R4/extension-geolocation.json.html
INSERT INTO public.hfj_res_ver
(pid, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, res_encoding, request_id, res_text, res_id, res_text_vc, res_type, res_ver, source_uri)
VALUES(nextval('SEQ_HFJ_RES_VER'), NULL, NULL, NULL, 'R4', false, now(), now(), 'JSON', NULL, NULL, currval('SEQ_HFJ_RESOURCE'), '{
                                                                                                                                    "resourceType" : "StructureDefinition",
                                                                                                                                    "id" : "geolocation",
                                                                                                                                    "extension" : [{
                                                                                                                                      "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-wg",
                                                                                                                                      "valueCode" : "fhir"
                                                                                                                                    },
                                                                                                                                    {
                                                                                                                                      "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-fmm",
                                                                                                                                      "valueInteger" : 1
                                                                                                                                    }],
                                                                                                                                    "url" : "http://hl7.org/fhir/StructureDefinition/geolocation",
                                                                                                                                    "version" : "4.0.1",
                                                                                                                                    "name" : "Geolocation",
                                                                                                                                    "title" : "Geolocation",
                                                                                                                                    "status" : "draft",
                                                                                                                                    "date" : "2013-12-05",
                                                                                                                                    "publisher" : "Health Level Seven International (FHIR Infrastructure)",
                                                                                                                                    "contact" : [{
                                                                                                                                      "telecom" : [{
                                                                                                                                        "system" : "url",
                                                                                                                                        "value" : "http://www.hl7.org/Special/committees/fiwg"
                                                                                                                                      }]
                                                                                                                                    }],
                                                                                                                                    "description" : "The absolute geographic location of the Location, expressed using the WGS84 datum (This is the same co-ordinate system used in KML).",
                                                                                                                                    "fhirVersion" : "4.0.1",
                                                                                                                                    "mapping" : [{
                                                                                                                                      "identity" : "rim",
                                                                                                                                      "uri" : "http://hl7.org/v3",
                                                                                                                                      "name" : "RIM Mapping"
                                                                                                                                    }],
                                                                                                                                    "kind" : "complex-type",
                                                                                                                                    "abstract" : false,
                                                                                                                                    "context" : [{
                                                                                                                                      "type" : "element",
                                                                                                                                      "expression" : "Address"
                                                                                                                                    }],
                                                                                                                                    "type" : "Extension",
                                                                                                                                    "baseDefinition" : "http://hl7.org/fhir/StructureDefinition/Extension",
                                                                                                                                    "derivation" : "constraint",
                                                                                                                                    "snapshot" : {
                                                                                                                                      "element" : [{
                                                                                                                                        "id" : "Extension",
                                                                                                                                        "path" : "Extension",
                                                                                                                                        "short" : "The absolute geographic location",
                                                                                                                                        "definition" : "The absolute geographic location of the Location, expressed using the WGS84 datum (This is the same co-ordinate system used in KML).",
                                                                                                                                        "comment" : "The extension can be further extended to include unique geolocation identifiers, confidence, altitude, etc.",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "condition" : ["ele-1"],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), value)])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.id",
                                                                                                                                        "path" : "Extension.id",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "Unique id for inter-element referencing",
                                                                                                                                        "definition" : "Unique id for the element within a resource (for internal references). This may be any string value that does not contain spaces.",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.id",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "extension" : [{
                                                                                                                                            "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-fhir-type",
                                                                                                                                            "valueUrl" : "string"
                                                                                                                                          }],
                                                                                                                                          "code" : "http://hl7.org/fhirpath/System.String"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "n/a"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension",
                                                                                                                                        "path" : "Extension.extension",
                                                                                                                                        "slicing" : {
                                                                                                                                          "discriminator" : [{
                                                                                                                                            "type" : "value",
                                                                                                                                            "path" : "url"
                                                                                                                                          }],
                                                                                                                                          "description" : "Extensions are always sliced by (at least) url",
                                                                                                                                          "rules" : "open"
                                                                                                                                        },
                                                                                                                                        "short" : "Additional content defined by implementations",
                                                                                                                                        "definition" : "May be used to represent additional information that is not part of the basic definition of the element. To make the use of extensions safe and manageable, there is a strict set of governance  applied to the definition and use of extensions. Though any implementer can define an extension, there is a set of requirements that SHALL be met as part of the definition of the extension.",
                                                                                                                                        "comment" : "There can be no stigma associated with the use of extensions by any application, project, or standard - regardless of the institution or jurisdiction that uses or defines the extensions.  The use of extensions is what allows the FHIR specification to retain a core level of simplicity for everyone.",
                                                                                                                                        "alias" : ["extensions",
                                                                                                                                        "user content"],
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "*",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), \"value\")])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "n/a"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude",
                                                                                                                                        "path" : "Extension.extension",
                                                                                                                                        "sliceName" : "latitude",
                                                                                                                                        "short" : "Latitude with WGS84 datum",
                                                                                                                                        "definition" : "Latitude. The value domain and the interpretation are the same as for the text of the latitude element in KML (see notes below).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), \"value\")])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.id",
                                                                                                                                        "path" : "Extension.extension.id",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "Unique id for inter-element referencing",
                                                                                                                                        "definition" : "Unique id for the element within a resource (for internal references). This may be any string value that does not contain spaces.",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.id",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "extension" : [{
                                                                                                                                            "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-fhir-type",
                                                                                                                                            "valueUrl" : "string"
                                                                                                                                          }],
                                                                                                                                          "code" : "http://hl7.org/fhirpath/System.String"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "n/a"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.extension",
                                                                                                                                        "path" : "Extension.extension.extension",
                                                                                                                                        "slicing" : {
                                                                                                                                          "discriminator" : [{
                                                                                                                                            "type" : "value",
                                                                                                                                            "path" : "url"
                                                                                                                                          }],
                                                                                                                                          "description" : "Extensions are always sliced by (at least) url",
                                                                                                                                          "rules" : "open"
                                                                                                                                        },
                                                                                                                                        "short" : "Extension",
                                                                                                                                        "definition" : "An Extension",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "0",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), \"value\")])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.url",
                                                                                                                                        "path" : "Extension.extension.url",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "identifies the meaning of the extension",
                                                                                                                                        "definition" : "Source of the definition for the extension code - a logical name or a URL.",
                                                                                                                                        "comment" : "The definition may point directly to a computable or human-readable definition of the extensibility codes, or it may be a logical URI as declared in some other specification. The definition SHALL be a URI for the Structure Definition defining the extension.",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.url",
                                                                                                                                          "min" : 1,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "uri"
                                                                                                                                        }],
                                                                                                                                        "fixedUri" : "latitude",
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.value[x]",
                                                                                                                                        "path" : "Extension.extension.value[x]",
                                                                                                                                        "short" : "Value of extension",
                                                                                                                                        "definition" : "Value of extension - must be one of a constrained set of the data types (see [Extensibility](http://hl7.org/fhir/extensibility.html) for a list).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.value[x]",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "decimal"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude",
                                                                                                                                        "path" : "Extension.extension",
                                                                                                                                        "sliceName" : "longitude",
                                                                                                                                        "short" : "Longitude with WGS84 datum",
                                                                                                                                        "definition" : "Longitude. The value domain and the interpretation are the same as for the text of the longitude element in KML (see notes below).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), \"value\")])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.id",
                                                                                                                                        "path" : "Extension.extension.id",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "Unique id for inter-element referencing",
                                                                                                                                        "definition" : "Unique id for the element within a resource (for internal references). This may be any string value that does not contain spaces.",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.id",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "extension" : [{
                                                                                                                                            "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-fhir-type",
                                                                                                                                            "valueUrl" : "string"
                                                                                                                                          }],
                                                                                                                                          "code" : "http://hl7.org/fhirpath/System.String"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "n/a"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.extension",
                                                                                                                                        "path" : "Extension.extension.extension",
                                                                                                                                        "slicing" : {
                                                                                                                                          "discriminator" : [{
                                                                                                                                            "type" : "value",
                                                                                                                                            "path" : "url"
                                                                                                                                          }],
                                                                                                                                          "description" : "Extensions are always sliced by (at least) url",
                                                                                                                                          "rules" : "open"
                                                                                                                                        },
                                                                                                                                        "short" : "Extension",
                                                                                                                                        "definition" : "An Extension",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "0",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Element.extension",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "*"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "key" : "ext-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "Must have either extensions or value[x], not both",
                                                                                                                                          "expression" : "extension.exists() != value.exists()",
                                                                                                                                          "xpath" : "exists(f:extension)!=exists(f:*[starts-with(local-name(.), \"value\")])",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Extension"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.url",
                                                                                                                                        "path" : "Extension.extension.url",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "identifies the meaning of the extension",
                                                                                                                                        "definition" : "Source of the definition for the extension code - a logical name or a URL.",
                                                                                                                                        "comment" : "The definition may point directly to a computable or human-readable definition of the extensibility codes, or it may be a logical URI as declared in some other specification. The definition SHALL be a URI for the Structure Definition defining the extension.",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.url",
                                                                                                                                          "min" : 1,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "uri"
                                                                                                                                        }],
                                                                                                                                        "fixedUri" : "longitude",
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.value[x]",
                                                                                                                                        "path" : "Extension.extension.value[x]",
                                                                                                                                        "short" : "Value of extension",
                                                                                                                                        "definition" : "Value of extension - must be one of a constrained set of the data types (see [Extensibility](http://hl7.org/fhir/extensibility.html) for a list).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.value[x]",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "decimal"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.url",
                                                                                                                                        "path" : "Extension.url",
                                                                                                                                        "representation" : ["xmlAttr"],
                                                                                                                                        "short" : "identifies the meaning of the extension",
                                                                                                                                        "definition" : "Source of the definition for the extension code - a logical name or a URL.",
                                                                                                                                        "comment" : "The definition may point directly to a computable or human-readable definition of the extensibility codes, or it may be a logical URI as declared in some other specification. The definition SHALL be a URI for the Structure Definition defining the extension.",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.url",
                                                                                                                                          "min" : 1,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "extension" : [{
                                                                                                                                            "url" : "http://hl7.org/fhir/StructureDefinition/structuredefinition-fhir-type",
                                                                                                                                            "valueUrl" : "uri"
                                                                                                                                          }],
                                                                                                                                          "code" : "http://hl7.org/fhirpath/System.String"
                                                                                                                                        }],
                                                                                                                                        "fixedUri" : "http://hl7.org/fhir/StructureDefinition/geolocation",
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.value[x]",
                                                                                                                                        "path" : "Extension.value[x]",
                                                                                                                                        "short" : "Value of extension",
                                                                                                                                        "definition" : "Value of extension - must be one of a constrained set of the data types (see [Extensibility](http://hl7.org/fhir/extensibility.html) for a list).",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "0",
                                                                                                                                        "base" : {
                                                                                                                                          "path" : "Extension.value[x]",
                                                                                                                                          "min" : 0,
                                                                                                                                          "max" : "1"
                                                                                                                                        },
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "base64Binary"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "boolean"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "canonical"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "code"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "date"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "dateTime"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "decimal"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "id"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "instant"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "integer"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "markdown"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "oid"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "positiveInt"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "string"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "time"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "unsignedInt"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "uri"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "url"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "uuid"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Address"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Age"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Annotation"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Attachment"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "CodeableConcept"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Coding"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "ContactPoint"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Count"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Distance"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Duration"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "HumanName"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Identifier"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Money"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Period"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Quantity"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Range"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Ratio"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Reference"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "SampledData"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Signature"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Timing"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "ContactDetail"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Contributor"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "DataRequirement"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Expression"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "ParameterDefinition"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "RelatedArtifact"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "TriggerDefinition"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "UsageContext"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Dosage"
                                                                                                                                        },
                                                                                                                                        {
                                                                                                                                          "code" : "Meta"
                                                                                                                                        }],
                                                                                                                                        "constraint" : [{
                                                                                                                                          "key" : "ele-1",
                                                                                                                                          "severity" : "error",
                                                                                                                                          "human" : "All FHIR elements must have a @value or children",
                                                                                                                                          "expression" : "hasValue() or (children().count() > id.count())",
                                                                                                                                          "xpath" : "@value|f:*|h:div",
                                                                                                                                          "source" : "http://hl7.org/fhir/StructureDefinition/Element"
                                                                                                                                        }],
                                                                                                                                        "isModifier" : false,
                                                                                                                                        "isSummary" : false,
                                                                                                                                        "mapping" : [{
                                                                                                                                          "identity" : "rim",
                                                                                                                                          "map" : "N/A"
                                                                                                                                        }]
                                                                                                                                      }]
                                                                                                                                    },
                                                                                                                                    "differential" : {
                                                                                                                                      "element" : [{
                                                                                                                                        "id" : "Extension",
                                                                                                                                        "path" : "Extension",
                                                                                                                                        "short" : "The absolute geographic location",
                                                                                                                                        "definition" : "The absolute geographic location of the Location, expressed using the WGS84 datum (This is the same co-ordinate system used in KML).",
                                                                                                                                        "comment" : "The extension can be further extended to include unique geolocation identifiers, confidence, altitude, etc.",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "1"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude",
                                                                                                                                        "path" : "Extension.extension",
                                                                                                                                        "sliceName" : "latitude",
                                                                                                                                        "short" : "Latitude with WGS84 datum",
                                                                                                                                        "definition" : "Latitude. The value domain and the interpretation are the same as for the text of the latitude element in KML (see notes below).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.extension",
                                                                                                                                        "path" : "Extension.extension.extension",
                                                                                                                                        "max" : "0"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.url",
                                                                                                                                        "path" : "Extension.extension.url",
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "uri"
                                                                                                                                        }],
                                                                                                                                        "fixedUri" : "latitude"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:latitude.value[x]",
                                                                                                                                        "path" : "Extension.extension.value[x]",
                                                                                                                                        "min" : 1,
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "decimal"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude",
                                                                                                                                        "path" : "Extension.extension",
                                                                                                                                        "sliceName" : "longitude",
                                                                                                                                        "short" : "Longitude with WGS84 datum",
                                                                                                                                        "definition" : "Longitude. The value domain and the interpretation are the same as for the text of the longitude element in KML (see notes below).",
                                                                                                                                        "min" : 1,
                                                                                                                                        "max" : "1",
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "Extension"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.extension",
                                                                                                                                        "path" : "Extension.extension.extension",
                                                                                                                                        "max" : "0"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.url",
                                                                                                                                        "path" : "Extension.extension.url",
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "uri"
                                                                                                                                        }],
                                                                                                                                        "fixedUri" : "longitude"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.extension:longitude.value[x]",
                                                                                                                                        "path" : "Extension.extension.value[x]",
                                                                                                                                        "min" : 1,
                                                                                                                                        "type" : [{
                                                                                                                                          "code" : "decimal"
                                                                                                                                        }]
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.url",
                                                                                                                                        "path" : "Extension.url",
                                                                                                                                        "fixedUri" : "http://hl7.org/fhir/StructureDefinition/geolocation"
                                                                                                                                      },
                                                                                                                                      {
                                                                                                                                        "id" : "Extension.value[x]",
                                                                                                                                        "path" : "Extension.value[x]",
                                                                                                                                        "min" : 0,
                                                                                                                                        "max" : "0"
                                                                                                                                      }]
                                                                                                                                    }
                                                                                                                                  }', 'StructureDefinition', 1, NULL);
